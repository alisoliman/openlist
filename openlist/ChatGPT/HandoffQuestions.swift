//
//  HandoffQuestions.swift
//  openlist
//

import SwiftUI

#if os(macOS)
private typealias FactFlow = NXFlow
#else
private typealias FactFlow = OLFlowLayout
#endif

/// A proposal stays editable, including the actual instruction. The service
/// can choose among these controls but can't supply interface code or actions.
struct HandoffBriefEditor<AdditionalFields: View>: View {
    @Bindable var brief: HandoffProposal
    let field: FocusState<HandoffField?>.Binding
    var replying = false
    var taskHasNote = false
    var sharingNote = false
    var reveal: ((Int) -> Void)?
    @ViewBuilder let additionalFields: () -> AdditionalFields
    @State private var editingAsk = false
    @State private var showExtras = false

    private var optional: [Int] {
        guard !replying else { return [] }
        return brief.plan.questions.indices.filter { !brief.plan.questions[$0].required }
    }

    private var request: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if editingAsk {
                TextField("What should the result include?", text: $brief.ask, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...8)
                    .focused(field, equals: .ask)
                    .accessibilityIdentifier("handoff.ask")
            } else {
                Text(verbatim: brief.ask.isEmpty ? "Add a request to continue" : brief.ask)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(HandoffStyle.ink)
                    .accessibilityIdentifier("handoff.proposal")
            }
            Spacer(minLength: 0)
            Button {
                editingAsk.toggle()
                field.wrappedValue = editingAsk ? .ask : nil
            } label: {
                Image(systemName: editingAsk ? "checkmark" : "pencil")
                    .font(HandoffStyle.label)
                    .foregroundStyle(HandoffStyle.muted)
                    .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit)
                    .contentShape(.rect)
            }
            .handoffPress()
            .accessibilityLabel(editingAsk ? "Finish editing request" : "Edit request")
            .accessibilityIdentifier("handoff.editAsk")
        }
        .padding(.vertical, editingAsk ? 8 : 0)
        .padding(.leading, editingAsk ? 12 : 0)
        .background(editingAsk ? HandoffStyle.well : .clear, in: .rect(cornerRadius: 12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The dot already has the request. Put a short follow-up
            // directly in the task, with the original in the send preview.
            if !replying { request }
            let extras = optional
            let single = replying && brief.plan.questions.count == 1 &&
                [.choice, .multiple, .text].contains(brief.plan.questions[0].kind)
            if single {
                HandoffQuestion(question: brief.plan.questions[0], answer: $brief.answers[0], index: 0, field: field)
                    .id(HandoffField.answer(0))
            }
            let required = brief.plan.questions.indices.filter { !single && !extras.contains($0) }
            let hasDetails = !brief.extra.isEmpty || sharingNote
            FactFlow(spacing: 7) {
                ForEach(required + extras.filter { showExtras || brief.answers[$0] != HandoffFieldValue() }, id: \.self) { index in
                    HandoffFact(question: brief.plan.questions[index], answer: $brief.answers[index], index: index)
                        .id(HandoffField.answer(index))
                }
                if !hasDetails || !extras.isEmpty {
                    Button {
                        field.wrappedValue = nil
                        showExtras.toggle()
                        if showExtras, let index = extras.first { reveal?(index) }
                    } label: {
                        Label(showExtras ? "Less" : "Details", systemImage: showExtras ? "minus" : "plus")
                            .font(HandoffStyle.label)
                            .foregroundStyle(HandoffStyle.muted)
                            .padding(.horizontal, 6)
                            .frame(minHeight: HandoffStyle.hit)
                            .contentShape(.rect)
                    }
                    .handoffPress()
                    .help("Preferences, instructions and what to share")
                    .accessibilityLabel(showExtras ? "Fewer details" : "Add details")
                    .accessibilityIdentifier(showExtras ? "handoff.less" : "handoff.extras")
                }
            }
            if showExtras || hasDetails { additionalFields() }
        }
        .id(brief.id)
    }
}

/// A task shows the facts it needs, in the space of one sentence. Only
/// the answer being edited gets an editor. Orphaned popovers cannot
/// overwrite an answer updated in another window.
private struct HandoffFact: View {
    let question: HandoffPlan.Question
    @Binding var answer: HandoffFieldValue
    let index: Int
    @State private var showing = false
    @State private var draft = HandoffFieldValue()
    #if os(iOS)
    @State private var height: CGFloat = 320
    #endif
    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var focus: HandoffField?
    @Environment(\.calendar) private var calendar

    private var symbol: String {
        switch question.kind {
        case .guests: "person.2"
        case .stay, .date: "calendar"
        case .count: "number"
        case .duration: "clock"
        case .budget: "banknote"
        case .choice, .multiple: "list.bullet"
        case .text: "text.cursor"
        }
    }

    private var label: String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        if let reply = answer.reply(to: question) {
            switch question.kind {
            case .stay:
                if let range = answer.stayRange(in: calendar), let nights = answer.nights {
                    let sameYear = calendar.isDate(range.lowerBound, equalTo: range.upperBound, toGranularity: .year)
                    let first = range.lowerBound.formatted(sameYear ? style : style.year())
                    let last = range.upperBound.formatted(style.year())
                    return "\(first) – \(last) · \(nights) \(nights == 1 ? "night" : "nights")"
                }
            case .date:
                if let date = answer.localDay(answer.start, in: calendar) { return date.formatted(style.year()) }
            case .guests:
                if answer.party == .solo || answer.party == .pair { return answer.party?.rawValue ?? reply }
                if answer.party != .other {
                    return "\(answer.adults) \(answer.adults == 1 ? "adult" : "adults")" +
                        (answer.children > 0 ? ", \(answer.children) \(answer.children == 1 ? "child" : "children")" : "")
                }
            default: break
            }
            return reply
        }
        switch question.kind {
        case .guests: return "Guests"
        case .stay: return "Dates"
        default: return question.label
        }
    }

    var body: some View {
        let value = answer.reply(to: question)
        Button {
            draft = answer
            showing = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(HandoffStyle.meta.weight(.medium))
                Text(verbatim: label)
                    .lineLimit(type.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                if value == nil, question.required {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }
            }
            .font(HandoffStyle.label)
            .foregroundStyle(question.required || value != nil ? HandoffStyle.ink : HandoffStyle.muted)
            .frame(minHeight: HandoffStyle.hit)
            #if os(macOS)
            .frame(maxWidth: 285)
            .fixedSize(horizontal: true, vertical: false)
            #endif
            .padding(.horizontal, 11)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .handoffPress()
        .accessibilityLabel(question.label)
        .accessibilityValue(value ?? (question.required ? "Required" : "Optional"))
        .accessibilityIdentifier("handoff.fact.\(index).\(question.kind.rawValue)")
        .help([question.label, value].compactMap { $0 }.joined(separator: "\n"))
        #if os(macOS)
        .popover(isPresented: $showing) { editor.frame(width: 366) }
        #else
        .sheet(isPresented: $showing) {
            ScrollView {
                editor.onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(ceil(height))])
            .olSheet(grabber: false)
        }
        #endif
        .onChange(of: answer) { showing = false }
    }

    private var editor: some View {
        let actions = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 14) {
            HandoffQuestion(question: question, answer: $draft, index: index, field: $focus)
            actions {
                Button { showing = false } label: { Text("Cancel").font(HandoffStyle.label).handoffTarget() }
                    .handoffPress()
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("handoff.fact.cancel")
                if !type.isAccessibilitySize { Spacer(minLength: 4) }
                if !question.required, answer != HandoffFieldValue() {
                    Button("Clear") { answer = HandoffFieldValue(); showing = false }
                        .handoffPress()
                }
                Button("Done", action: apply)
                    .buttonStyle(HandoffPrimary())
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.incomplete(for: question))
                    .accessibilityIdentifier("handoff.fact.done")
            }
        }
        .foregroundStyle(HandoffStyle.ink)
        .font(HandoffStyle.body)
        .tint(HandoffStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(HandoffStyle.paper)
        .onChange(of: draft.party) { _, party in
            if party == .solo || party == .pair { apply() }
        }
        .onChange(of: draft.picks) {
            if question.kind == .choice, !draft.picks.isEmpty { apply() }
        }
    }

    private func apply() {
        guard !draft.incomplete(for: question) else { return }
        answer = draft
        showing = false
    }
}

private struct HandoffQuestion: View {
    let question: HandoffPlan.Question
    @Binding var answer: HandoffFieldValue
    let index: Int
    let field: FocusState<HandoffField?>.Binding
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.calendar) private var calendar
    @ScaledMetric(relativeTo: .caption) private var markWidth: CGFloat = 18
    private var answered: Bool { answer.reply(to: question) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if question.kind != .stay {
                HStack(alignment: .center, spacing: 8) {
                    Text(verbatim: question.label)
                        .font(HandoffStyle.label)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !question.required && !answered && !answer.incomplete(for: question) {
                        Text("Optional").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    }
                }
            }
            controls
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("handoff.question.\(index).\(question.kind.rawValue)")
    }

    @ViewBuilder private var controls: some View {
        switch question.kind {
        case .guests:
            chips {
                ForEach(HandoffFieldValue.Party.allCases, id: \.self) { party in
                    chip(party.rawValue, selected: answer.party == party) {
                        if party != answer.party { answer.choose(party) }
                    }
                }
            }
            if let party = answer.party, ![.solo, .pair].contains(party) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { guests }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) { guests }
                }
                if party == .other {
                    shortText("Who’s it for? For example, my parents")
                }
            }
        case .stay:
            HandoffStayPicker(answer: $answer)
        case .date:
            CalendarMonthPicker(selection: answer.localDay(answer.start, in: calendar), calendar: calendar) {
                answer.arrive($0, calendar: calendar)
            }
        case .duration, .count:
            let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                numberField
                if question.kind == .duration {
                    options("Time unit", value: $answer.unit, choices: ["minutes", "hours", "days", "nights", "weeks", "months"]) {
                        answer.number == 1 ? String($0.dropLast()) : $0
                    }
                }
                HandoffCounter(label: "Amount", value: Binding(get: { answer.number ?? 0 }, set: {
                    answer.number = $0 == 0 ? nil : $0
                }), range: 0...9999)
            }
        case .budget:
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                shortText("Amount")
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                options("Currency", value: $answer.currency, choices: currencies) { $0 }
            }
            if answer.incomplete(for: question), !answer.text.isEmpty {
                Text("Enter a positive amount, for example 150 or 99.50.")
                    .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
            }
        case .choice, .multiple:
            chips {
                ForEach(question.options, id: \.self) { option in
                    chip(option, selected: answer.picks.contains(option)) {
                        if answer.picks.contains(option) { answer.picks.remove(option) }
                        else if question.kind == .choice { answer.picks = [option] }
                        else { answer.picks.insert(option) }
                    }
                }
            }
        case .text:
            shortText("Your answer")
        }
    }

    private var currencies: [String] {
        var seen = Set<String>()
        return ([Locale.current.currency?.identifier ?? "USD", "USD", "EUR", "GBP", "NZD", "AUD", "CAD", "JPY"]
                    + Locale.Currency.isoCurrencies.map(\.identifier).sorted()).filter { seen.insert($0).inserted }
    }

    private func shortText(_ prompt: String) -> some View {
        TextField(prompt, text: $answer.text, axis: .vertical)
            .focused(field, equals: .answer(index))
            .lineLimit(1...4)
            .answerField()
            .accessibilityLabel(question.label)
            .accessibilityIdentifier("handoff.answer.\(index)")
    }

    private var numberField: some View {
        TextField("Amount", text: Binding(get: { answer.number.map(String.init) ?? "" }, set: { raw in
            if raw.isEmpty { answer.number = nil }
            else if let value = Int(raw), (1...9999).contains(value) { answer.number = value }
        }))
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
        .focused(field, equals: .answer(index))
        .answerField()
        .accessibilityLabel(question.label)
        .accessibilityIdentifier("handoff.answer.\(index)")
    }

    @ViewBuilder private var guests: some View {
        counter("Adults", value: $answer.adults, range: 1...50)
        counter("Children", value: $answer.children, range: 0...50)
    }

    private func counter(_ name: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            Text(name).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            HandoffCounter(label: name, value: value, range: range, display: String(value.wrappedValue))
        }
    }

    private func options(_ title: String, value: Binding<String>, choices: [String], name: @escaping (String) -> String) -> some View {
        Menu {
            Picker(title, selection: value) {
                ForEach(choices, id: \.self) { item in Text(verbatim: name(item)).tag(item) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: name(value.wrappedValue)).font(HandoffStyle.label)
                Image(systemName: "chevron.down").font(HandoffStyle.meta)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .capsule)
        }
        #if os(macOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        #endif
        .handoffPress()
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityValue(name(value.wrappedValue))
    }

    private func chips(@ViewBuilder content: () -> some View) -> some View {
        FactFlow(spacing: 6) { content() }
    }

    private func chip(_ title: String, selected: Bool, choose: @escaping () -> Void) -> some View {
        // A selection must not push the next preference onto a different row.
        // Distribute the checkmark's width on both sides until it is selected.
        let inset: CGFloat = selected || question.kind == .guests ? 12 : 12 + markWidth / 2
        return Button(action: choose) {
            HStack(spacing: 0) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(HandoffStyle.meta.weight(.bold))
                        .frame(width: markWidth, alignment: .leading)
                }
                Text(verbatim: title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .font(HandoffStyle.body.weight(.medium))
            .foregroundStyle(selected ? HandoffStyle.inverse : HandoffStyle.ink)
            .padding(.horizontal, inset)
            .padding(.vertical, 5)
            .frame(minHeight: HandoffStyle.hit)
            #if os(macOS)
            .frame(maxWidth: 450)
            .fixedSize(horizontal: true, vertical: false)
            #endif
            .background(selected ? HandoffStyle.ink : HandoffStyle.well, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .handoffPress()
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    func answerField() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 10))
    }
}
