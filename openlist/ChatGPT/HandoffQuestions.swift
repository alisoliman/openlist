//
//  HandoffQuestions.swift
//  openlist
//

import SwiftUI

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
        let questions = brief.plan.questions
        guard !replying, questions.contains(where: \.required) else { return [] }
        return questions.indices.filter { !questions[$0].required }
    }

    private func optionalLabel(_ extras: [Int]) -> some View {
        let labels = extras.map { brief.plan.questions[$0].label }
            + [taskHasNote ? "Instructions and task note" : "Instructions"]
        let title = Label("Optional details", systemImage: "plus.circle").font(HandoffStyle.label)
        let summary = Text(verbatim: labels.joined(separator: " · "))
            .font(HandoffStyle.meta)
            .foregroundStyle(HandoffStyle.muted)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                summary
            }.fixedSize()
            VStack(alignment: .leading, spacing: 5) {
                title
                summary.fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: HandoffStyle.hit, alignment: .leading)
        .contentShape(.rect)
    }

    @ViewBuilder private func question(_ index: Int) -> some View {
        HandoffQuestion(question: brief.plan.questions[index], answer: $brief.answers[index], index: index, field: field)
            .id(HandoffField.answer(index))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    let action = brief.plan.intent.action
                    Label(replying ? "Reply to my dot" : action?.name ?? "Request",
                          systemImage: replying ? "bubble.left.and.bubble.right" : action?.symbol ?? "paperplane")
                        .font(HandoffStyle.meta.weight(.semibold))
                        .foregroundStyle(HandoffStyle.muted)
                    Spacer(minLength: 0)
                    Button {
                        editingAsk.toggle()
                        field.wrappedValue = editingAsk ? .ask : nil
                    } label: {
                        Text(editingAsk ? "Done" : "Edit").font(HandoffStyle.meta.weight(.semibold)).handoffTarget()
                    }
                    .handoffPress()
                    .accessibilityLabel(editingAsk ? "Finish editing request" : "Edit request")
                    .accessibilityIdentifier("handoff.editAsk")
                }
                if editingAsk {
                    TextField("What should the result include?", text: $brief.ask, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(2...8)
                        .focused(field, equals: .ask)
                        .accessibilityIdentifier("handoff.ask")
                } else {
                    Text(verbatim: brief.ask.isEmpty ? "Add a request to continue" : brief.ask)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("handoff.proposal")
                }
                if brief.plan.intent == .research {
                    Text("Search providers may receive queries about this task.")
                        .font(HandoffStyle.meta)
                        .foregroundStyle(HandoffStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("handoff.searchNotice")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            let extras = optional
            ForEach(brief.plan.questions.indices.filter { !extras.contains($0) }, id: \.self) { question($0) }
            // Keep optional answers in sight once the person starts. This also
            // makes a half-entered date range or budget reachable on reopening.
            if let first = extras.first, !showExtras, brief.extra.isEmpty, !sharingNote,
               extras.allSatisfy({ brief.answers[$0] == HandoffFieldValue() }) {
                Button {
                    field.wrappedValue = nil
                    showExtras = true
                    reveal?(first)
                } label: {
                    optionalLabel(extras)
                }
                .handoffPress()
                .accessibilityIdentifier("handoff.extras")
            } else {
                ForEach(extras, id: \.self) { question($0) }
                additionalFields()
            }
        }
        .id(brief.id)
    }
}

private struct HandoffQuestion: View {
    let question: HandoffPlan.Question
    @Binding var answer: HandoffFieldValue
    let index: Int
    let field: FocusState<HandoffField?>.Binding
    @Environment(\.dynamicTypeSize) private var type
    private var answered: Bool { answer.reply(to: question) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: question.label)
                    .font(HandoffStyle.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !question.required && !answered && !answer.incomplete(for: question) {
                    Text("Optional").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                } else if answer != HandoffFieldValue() {
                    Button { answer = HandoffFieldValue() } label: {
                        Text("Clear").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted).handoffTarget()
                    }
                    .handoffPress()
                    .accessibilityLabel("Clear answer for \(question.label)")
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
                    chip(party.rawValue, selected: answer.party == party) { answer.choose(party) }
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
            StayDates(answer: $answer)
        case .date:
            HandoffDayButton(label: "Date", value: answer.localDay(answer.start)) { answer.arrive($0) }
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
        #if os(macOS)
        NXFlow(spacing: 6) { content() }
        #else
        OLFlowLayout { content() }
        #endif
    }

    private func chip(_ title: String, selected: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 5) {
                if selected { Image(systemName: "checkmark").font(HandoffStyle.meta.weight(.bold)) }
                Text(verbatim: title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .font(HandoffStyle.body.weight(.medium))
            .foregroundStyle(selected ? HandoffStyle.inverse : HandoffStyle.ink)
            .padding(.horizontal, 12)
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
