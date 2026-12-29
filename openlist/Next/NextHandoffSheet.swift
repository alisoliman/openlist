//
//  NextHandoffSheet.swift
//  openlist
//
//  What hangs from a task as it's handed off, only when there's something
//  Openlist can't know: the agent's questions, one at a time and each with
//  the control that fits it, and the sentence that says what will happen,
//  whose underlined words are menus.
//

import SwiftUI

struct NXHandoffSheetLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var size: CGSize = .zero

    var body: some View {
        let handoffs = env.handoffs
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let sheet = handoffs.sheet {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { handoffs.closeSheet() }
                        .accessibilityHidden(true)
                    // From its row, or in the middle when the page doesn't have it.
                    let middle = CGRect(x: geo.size.width / 2 - 226, y: geo.size.height * 0.24, width: 452, height: 0)
                    let from = handoffs.sheetAnchor == .zero ? middle : handoffs.sheetAnchor
                    let above = sheet.isAbove || from.maxY + size.height + 20 > geo.size.height
                    let x = sheet.isAbove ? from.maxX - size.width : from.minX + 30
                    NXHandoffSheet(sheet: sheet)
                        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                        .transition(NXMotion.appearing(.scale(scale: 0.94, anchor: above ? .bottomLeading : .topLeading).combined(with: .opacity), style))
                        .offset(x: min(max(16, x), max(16, geo.size.width - size.width - 16)),
                                y: max(16, above ? from.minY - size.height - 8 : from.maxY + 6))
                }
            }
        }
    }
}

struct NXHandoffSheet: View {
    @Environment(\.nextStyle) private var style
    let sheet: HandoffSheet

    var body: some View {
        Group {
            if let answer = sheet.answer {
                NXHandoffQuestion(answer: answer).id(answer.question.id)
                    .transition(NXMotion.transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)),
                                                                removal: .opacity.combined(with: .offset(x: -24))), style))
            } else {
                NXHandoffSentence(sheet: sheet).transition(.opacity)
            }
        }
        .padding(18)
        .frame(width: 392)
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.panel)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .compositingGroup()
            .shadow(color: NX.edgeShadow, radius: 1, y: 1)
            .shadow(color: NX.raisedShadow, radius: 28, y: 16)
        }
        .animation(NXMotion.state(style), value: sheet)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Questions

/// One question from the agent. Return takes the answer in ink, which starts
/// as the agent's own, so agreeing is one key. A click only chooses, and a
/// number chooses and goes on. The last one says where the task goes.
private struct NXHandoffQuestion: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let answer: HandoffAnswer
    @FocusState private var writing: Bool

    var body: some View {
        let handoffs = env.handoffs
        let question = answer.question
        let count = handoffs.sheet?.ids.first.flatMap { handoffs.briefs[$0]?.questions.count } ?? 1
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                if question.id > 0 {
                    Button { handoffs.previousQuestion() } label: { Image(systemName: "chevron.left").font(.system(size: NXGlyph.chip, weight: .semibold)) }
                        .buttonStyle(NXIconButtonStyle(size: 22, radius: 7))
                        .help("The question before")
                        .accessibilityLabel("The question before")
                        .padding(.leading, -5)
                }
                Text("Before \(handoffs.sheet?.choices.agent.name ?? "it") starts" + (count > 1 ? " · \(question.id + 1) of \(count)" : ""))
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            .frame(height: 22)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: question.ask)
                    .font(.system(size: NXType.title, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let why = question.why {
                    Text(verbatim: why)
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            switch question.kind {
            case .yesNo: HStack(spacing: 8) { ForEach(question.options.indices, id: \.self) { option($0, fills: true) } }
            case .choice, .several: VStack(spacing: 4) { ForEach(question.options.indices, id: \.self) { option($0, fills: false) } }
            case .text: EmptyView()
            }
            // Its options are never all there is to say.
            field(question)
            HStack(spacing: 12) {
                let last = question.id == count - 1 && handoffs.sheet?.wantsSentence != true
                Text(verbatim: last ? handoffs.sheet.map { handoffs.destination($0.choices) } ?? "" : "")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                NXHandoffButton(title: last ? "Hand Off" : "Next", ink: true, key: "↵", height: 34) { handoffs.confirmSheet() }
                    .opacity(answer.said == nil ? 0.4 : 1)
                    .disabled(answer.said == nil)
            }
        }
        .onAppear { if answer.isWriting { DispatchQueue.main.async { writing = true } } }
        .onChange(of: answer.isWriting) { _, now in writing = now }
    }

    private func option(_ index: Int, fills: Bool) -> some View {
        let several = answer.question.kind == .several
        let option = answer.question.options[index]
        let ticked = several ? answer.ticked.contains(index) : answer.highlighted == index && !answer.isWriting
        // The one Return says is in ink. Ticked ones carry a tick, and the keyboard's place a rim.
        let ink = ticked && !several, isPick = answer.question.pick.picks.contains(index)
        return Button { choose(index) } label: {
            HStack(alignment: .center, spacing: 10) {
                if several {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ticked ? NX.ink : .clear)
                        RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(ticked ? .clear : NX.openRing, lineWidth: 1.5)
                        if ticked { Image(systemName: "checkmark").font(.system(size: NXGlyph.tick, weight: .heavy)).foregroundStyle(NX.onPrimary) }
                    }
                    .frame(width: 16, height: 16)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: option.label).font(.system(size: NXType.subhead, weight: ink || several && ticked ? .semibold : .medium)).foregroundStyle(ink ? NX.onPrimary : NX.ink)
                    if let detail = option.detail {
                        Text(verbatim: detail).font(.system(size: NXType.callout)).foregroundStyle(ink ? NX.onPrimary.opacity(0.72) : NX.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                // Yes and No have no room for the word: what's chosen first says it.
                if isPick, !fills {
                    Text("Suggested").font(.system(size: NXType.caption)).foregroundStyle(ink ? NX.onPrimary.opacity(0.72) : NX.textSecondary).fixedSize()
                }
                NXCap("\(index + 1)", onInk: ink)
            }
            .padding(.leading, 14)
            .padding(.trailing, 11)
            .padding(.vertical, option.detail == nil ? 9 : 8)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 38)
            .background(ink ? NX.ink : NX.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if several, answer.highlighted == index, !answer.isWriting {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NX.ink(0.35), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(NXPressable(ink ? .lift : .dim))
        .accessibilityAddTraits(ticked ? .isSelected : [])
        .accessibilityHint(isPick ? "Suggested" : "")
    }

    private func choose(_ index: Int) {
        guard var answer = env.handoffs.sheet?.answer else { return }
        _ = answer.press(index + 1)
        env.handoffs.sheet?.answer = answer
        writing = false
    }

    private func field(_ question: HandoffBrief.Question) -> some View {
        let isAnswer = question.kind == .text
        let prompt = isAnswer ? "In a few words" : question.kind == .several ? "Add something…" : "Something else…"
        // As its card leaves, a field still says it lost the keyboard: the next question's answer isn't its to change.
        let isCurrent = { env.handoffs.sheet?.answer?.question.id == question.id }
        let words = Binding(get: { isCurrent() ? env.handoffs.sheet?.answer?.words ?? "" : answer.words },
                            set: { if isCurrent() { env.handoffs.sheet?.answer?.words = $0 } })
        return TextField("Something else", text: words, prompt: Text(prompt).foregroundStyle(NX.textSecondary), axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...4)
            .font(.system(size: NXType.subhead))
            .foregroundStyle(NX.ink)
            .focused($writing)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(isAnswer || writing ? NX.well : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { if writing { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NX.ink(0.35), lineWidth: 1) } }
            .onChange(of: writing) { _, now in
                guard isCurrent() else { return }
                // Left empty, or for an option, the options have it again.
                if now || isAnswer { env.handoffs.sheet?.answer?.isWriting = true }
                else if env.handoffs.sheet?.answer?.words.isEmpty == true { env.handoffs.sheet?.answer?.isWriting = false }
            }
            .accessibilityLabel(isAnswer ? question.ask : question.kind == .several ? "Add something" : "Something else")
    }
}

// MARK: - The sentence

private struct NXHandoffSentence: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let sheet: HandoffSheet

    var body: some View {
        let handoffs = env.handoffs
        let choices = sheet.choices
        let background = handoffs.runsInBackground(choices)
        VStack(alignment: .leading, spacing: 16) {
            NXFlow(spacing: 5, alignment: .center) {
                word(choices.agent.name) {
                    ForEach(handoffs.agents) { agent in
                        Toggle(agent.name, isOn: Binding(get: { choices.agent == agent }, set: { _ in change { ($0.agent, $0.background) = (agent, nil) } }))
                    }
                    if handoffs.canStart(choices.agent) {
                        Divider()
                        Toggle("In the Background", isOn: Binding(get: { background }, set: { _ in change { $0.background = true } }))
                        Toggle("In Its Own Window", isOn: Binding(get: { !background }, set: { _ in change { $0.background = false } }))
                    }
                }
                plain(background ? "works in" : "opens in")
                word(choices.place?.name ?? (choices.hasNoFolder ? "no folder" : "a folder…"), missing: !choices.knowsFolder, after: ",") {
                    ForEach(handoffs.recentPlaces, id: \.path) { place in
                        Toggle(place.name, isOn: Binding(get: { choices.place?.path == place.path }, set: { _ in change { ($0.place, $0.hasNoFolder) = (place, false) } }))
                    }
                    if !handoffs.recentPlaces.isEmpty { Divider() }
                    Button("Choose…") { handoffs.chooseFolder() }
                    Button("No Folder") { change { ($0.place, $0.hasNoFolder) = (nil, true) } }
                }
                if background, choices.place != nil {
                    plain(choices.opensPullRequest ? "opens" : "leaves")
                    word(choices.opensPullRequest ? "a draft pull request" : "a branch", after: ",") {
                        Toggle("A Branch on This Mac", isOn: Binding(get: { !choices.opensPullRequest }, set: { _ in change { $0.opensPullRequest = false } }))
                        Toggle("A Draft Pull Request", isOn: Binding(get: { choices.opensPullRequest }, set: { _ in change { $0.opensPullRequest = true } }))
                    }
                } else if !background {
                    plain("I press")
                    plain("Return,")
                }
                plain("and")
                word(choices.agentCompletes ? "it completes the task" : "I check it", after: ".") {
                    Toggle("I Check It", isOn: Binding(get: { !choices.agentCompletes }, set: { _ in change { $0.agentCompletes = false } }))
                    Toggle("It Completes the Task", isOn: Binding(get: { choices.agentCompletes }, set: { _ in change { $0.agentCompletes = true } }))
                }
            }
            if case .outsideWords(let source) = sheet.reason { outside(source) }
            else if handoffs.installedLocally(choices.agent), handoffs.isEnabled(choices.agent), !handoffs.isConnected(choices.agent), !background { NXConnectOffer(agent: choices.agent) }
            HStack(alignment: .center, spacing: 12) {
                Text(note(background))
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let ready = choices.knowsFolder
                let goes = !ready || (background || sheet.ids.count == 1) && handoffs.canGo(choices)
                NXHandoffButton(title: ready ? "Hand Off" : "Choose Folder…", ink: true, key: sheet.needsClick && ready ? nil : "↵", height: 34) {
                    handoffs.confirmSheet(byButton: true)
                }
                .opacity(goes ? 1 : 0.4)
                .disabled(!goes)
            }
        }
    }

    /// One line at most: why it's asking, or what someone would want to know before it goes.
    private func note(_ background: Bool) -> String {
        let choices = sheet.choices
        if !env.handoffs.isEnabled(choices.agent) { return "\(choices.agent.name) is off. Choose another agent." }
        switch sheet.reason {
        case .disabled(let agent): return "\(agent.name) is off. Confirm the new agent before sharing this task."
        case .folderGone(let name) where choices.place?.name == name: return "Can’t find \(name). Choose where it is now."
        case .cannotRun where !background && choices.background != false: return "\(choices.agent.name) can’t start in the background now. Open T3 Code, or use its own window."
        case .severalWindows where !background: return "Several at once go only in the background."
        default: break
        }
        guard choices.knowsFolder else { return "From Openlist, it sees only this task." }
        if background, let facts = choices.place?.facts() {
            return facts.isRepository ? "It works in a copy. Changes you haven’t committed stay here." : "Without Git, its changes can’t be undone in \(choices.place?.name ?? "it")."
        }
        if !background, !env.handoffs.isConnected(choices.agent), let id = sheet.ids.first {
            let files = env.store.attachments(for: id).count
            if files > 0 { return files == 1 ? "Its file stays in Openlist." : "Its \(files) files stay in Openlist." }
        }
        return sheet.ids.contains { env.store.block(id: $0)?.listID.flatMap { env.store.list(id: $0) }?.isSystemInbox == true } ? "From Openlist, it sees only this task." : "Next time, H does the same."
    }

    /// Words that may be someone else's, as the agent would get them.
    private func outside(_ source: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(source). Check what the agent will read.")
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.ink)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(verbatim: sheet.words ?? "")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textStrong)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            .background(NX.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func change(_ make: (inout HandoffChoices) -> Void) {
        guard var choices = env.handoffs.sheet?.choices else { return }
        make(&choices)
        withAnimation(NXMotion.state(style)) { env.handoffs.sheet?.choices = choices }
    }

    private func plain(_ text: String) -> some View {
        Text(text).font(.system(size: NXType.title)).foregroundStyle(NX.textSecondary).fixedSize()
    }

    private func word(_ text: String, missing: Bool = false, after: String = "", @ViewBuilder _ choices: () -> some View) -> some View {
        Menu { choices() } label: {
            HStack(spacing: 0) {
                Text(verbatim: text)
                    .font(.system(size: NXType.title, weight: .semibold))
                    .foregroundStyle(missing ? NX.textSecondary : NX.ink)
                    .contentTransition(.opacity)
                    .overlay(alignment: .bottom) {
                        NXDottedRule().stroke(NX.openRing, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.5, 3.4])).frame(height: 1).offset(y: 2)
                    }
                Text(after).font(.system(size: NXType.title)).foregroundStyle(NX.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(NXPressable(.dim))
        .fixedSize()
    }
}

private nonisolated struct NXDottedRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

/// For an agent that can't say how it's going yet. The handoff goes ahead without it.
struct NXConnectOffer: View {
    @Environment(AppEnvironment.self) private var env
    let agent: HandoffAgent

    var body: some View {
        HStack(spacing: 12) {
            Text("Connect \(agent.name) once to see how it’s going from here.")
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textStrong)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                env.handoffs.closeSheet()
                env.handoffs.openSettings()
            } label: {
                Text("Connect…").font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(NX.ink(0.07), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.dim))
            .fixedSize()
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(NX.ink(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The sheet's keys, which come before the page's. True when it took one.
@MainActor
enum NXHandoffKeys {
    /// J and K between the page's last row and Agents, at the sidebar's foot.
    static func move(by step: Int, env: AppEnvironment) -> Bool {
        let workbench = env.workbench
        let agents = Array(NXAgentsCorner.ids(env).prefix(NXAgentsCorner.limit))
        guard !agents.isEmpty, workbench.showsSidebar, workbench.selection.isEmpty, let focus = workbench.focusID else { return false }
        var next: UUID?
        if let index = agents.firstIndex(of: focus), !workbench.visibleIDs.contains(focus) {
            next = agents.indices.contains(index + step) ? agents[index + step] : step < 0 ? workbench.visibleIDs.last : focus
        } else if step > 0, focus == workbench.visibleIDs.last {
            next = agents.first
        }
        guard let next else { return false }
        workbench.focusID = next
        if env.navigator.openTaskID != nil { env.navigator.openTask(next) }
        return true
    }

    static func handle(_ event: NSEvent, env: AppEnvironment) -> Bool {
        let handoffs = env.handoffs
        guard let sheet = handoffs.sheet else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let isEnter = event.keyCode == 36 || event.keyCode == 76
        let isWriting = event.window?.firstResponder is NSText
        // An input method is still putting a word together.
        if let text = event.window?.firstResponder as? NSTextView, text.hasMarkedText() { return false }
        if event.keyCode == 53 { handoffs.closeSheet(); return true }
        if isEnter, flags.isEmpty { handoffs.confirmSheet(); return true }
        // The app's own commands, such as ⌘Q, still work over it.
        guard !flags.contains(.command) else { return false }
        guard var answer = sheet.answer else {
            if event.keyCode == 123, !isWriting { handoffs.previousQuestion() }
            return !isWriting
        }
        if isWriting, !answer.words.isEmpty || event.keyCode != 126 { return false }
        switch event.keyCode {
        // Past the last option, or with Tab, to a line of one's own.
        case 48: answer.isWriting = true
        case 125: if answer.highlighted == answer.question.options.count - 1 { answer.isWriting = true } else { answer.move(1) }
        case 126:
            // Up from an empty line of one's own goes back to the options.
            if answer.isWriting, answer.question.kind != .text { answer.isWriting = false } else { answer.move(-1) }
        case 123: handoffs.previousQuestion(); return true
        case 49 where answer.question.kind == .several: _ = answer.press(answer.highlighted + 1)
        default:
            let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if answer.question.kind == .yesNo, ["y", "n"].contains(typed) { answer.highlighted = typed == "y" ? 0 : 1; handoffs.sheet?.answer = answer; handoffs.confirmSheet(); return true }
            if ["j", "k"].contains(typed) { answer.move(typed == "j" ? 1 : -1); break }
            guard let number = Int(typed) else { return true }
            let done = answer.press(number)
            handoffs.sheet?.answer = answer
            if done { handoffs.confirmSheet() }
            return true
        }
        handoffs.sheet?.answer = answer
        return true
    }
}
