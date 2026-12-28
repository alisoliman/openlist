//
//  NextHandoffDetails.swift
//  openlist
//
//  The agent's part of a task's details, under the person's own note: what
//  it's doing or what it brought back, and the card's foot, which has one
//  line to write to it and one next thing.
//

import SwiftUI

struct NXHandoffDetails: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.openURL) private var openURL
    let task: Block

    var body: some View {
        let handoffs = env.handoffs
        if let handoff = handoffs.item(of: task) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    TimelineView(.periodic(from: .now, by: 20)) { context in
                        Text("\(handoff.agent.name) · " + (handoff.isYours ? NXAgentBanner.ago(handoff.stateAt, now: context.date)
                             : NXTaskHistory.time(handoff.handedOffAt, now: context.date)))
                            .font(.system(size: NXType.body, weight: .semibold))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                    }
                    if handoff.isYours { words(handoff) } else { NXHandoffTicker(handoff: handoff) }
                }
                if handoffs.hasChanged(task) { changed(handoff) }
                if !handoff.canReport { NXConnectOffer(agent: handoff.agent) }
                if let command = handoff.command, handoff.asksPermission {
                    Text(command)
                        .font(NX.mono(NXType.callout, weight: .regular))
                        .foregroundStyle(NX.ink)
                        .textSelection(.enabled)
                        .lineLimit(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(NX.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                if handoff.background, handoff.asksQuestion, !handoff.answers.isEmpty { NXHandoffAnswers(id: task.id, answers: handoff.answers) }
                let chat = handoffs.canOpenChat(handoff) && !handoff.asksPermission && (handoff.background || !handoff.isYours)
                if handoff.isYours && !handoff.links.isEmpty || handoff.thread?.branch != nil && handoff.isYours || chat {
                    NXFlow(spacing: 8, alignment: .center) {
                        if handoff.isYours {
                            ForEach(handoff.links, id: \.self) { link in
                                NXHandoffChip(symbol: HandoffLink.symbol(link), title: HandoffLink.title(link), help: link.absoluteString) { openURL(link) }
                            }
                            if let branch = handoff.thread?.branch, handoff.links.isEmpty { NXHandoffChip(symbol: "arrow.triangle.branch", title: branch, help: "The branch its work is on") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(branch, forType: .string)
                                env.workbench.showTray("Copied the branch’s name", icon: "doc.on.clipboard")
                            } }
                        }
                        if chat { NXHandoffChip(symbol: "arrow.up.right", title: "Open chat", help: "Open the chat with \(handoff.agent.name)") { handoffs.openChat(task.id) } }
                    }
                }
                if handoff.state == .back, !handoff.followUps.isEmpty { NXHandoffSuggested(id: task.id, tasks: handoff.followUps) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, task.note.isEmpty ? 0 : 20)
            .overlay(alignment: .top) { if !task.note.isEmpty { NXHairline(NX.border) } }
            .animation(NXMotion.state(style), value: handoff.state)
            .transition(NXMotion.appearing(.opacity.combined(with: .offset(y: 6)), style))
        } else if let brief = handoffs.brief(for: task) {
            NXHandoffPlan(task: task, brief: brief)
        }
    }

    /// Its result, its question or why it stopped. Plain text: an agent's
    /// words never carry a hidden link.
    @ViewBuilder
    private func words(_ handoff: Handoff) -> some View {
        let text = handoff.state == .stopped ? [handoff.need.map { $0 + "." }, handoff.detail].compactMap(\.self).joined(separator: " ")
            : handoff.asksPermission ? handoff.need ?? "" : handoff.summary ?? ""
        VStack(alignment: .leading, spacing: 8) {
            paragraph(text.isEmpty ? handoff.line(at: .now) : text)
            // What it had done before it stopped is still worth reading.
            if handoff.state == .stopped, let summary = handoff.summary, !handoff.summaryIsLastMessage { paragraph(summary) }
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: NXType.row))
            .lineSpacing(NXType.row * 1.5 - NX.lineHeight(NXType.row))
            .foregroundStyle(NX.ink)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private func changed(_ handoff: Handoff) -> some View {
        HStack(spacing: 10) {
            Text(handoff.background ? "The task has changed since." : "The task has changed since. \(handoff.agent.name) hasn’t seen that.")
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if handoff.background {
                Button("Tell \(handoff.agent.name)") { env.handoffs.tellChange(task.id) }
                    .buttonStyle(NXHoverButtonStyle(hover: NX.well, padding: EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10), foreground: NX.ink, hoverForeground: NX.ink))
                    .font(.system(size: NXType.body, weight: .medium))
            }
        }
    }
}

/// The last three things it did, the newest in ink at the foot.
private struct NXHandoffTicker: View {
    @Environment(\.nextStyle) private var style
    let handoff: Handoff
    private static let line: CGFloat = 24

    var body: some View {
        let recent = Array(handoff.updates.suffix(3))
        VStack(alignment: .leading, spacing: 0) {
            if recent.isEmpty || handoff.waits || handoff.state == .opened {
                NXHandoffLine(handoff: handoff).frame(height: Self.line).foregroundStyle(NX.ink)
            } else {
                ForEach(recent) { update in
                    Text(verbatim: update.text)
                        .foregroundStyle(update.id == recent.last?.id ? NX.ink : NX.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: Self.line)
                        .transition(NXMotion.transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)),
                                                                    removal: .opacity.combined(with: .offset(y: -10))), style))
                }
            }
        }
        .font(.system(size: NXType.row))
        .animation(NXMotion.state(style), value: recent.map(\.id))
        .accessibilityElement(children: .combine)
    }
}

/// The answers it offers to its own question, its own pick in ink, keyed by
/// number as the Inbox keys its lists.
private struct NXHandoffAnswers: View {
    @Environment(AppEnvironment.self) private var env
    let id: UUID
    let answers: [String]

    var body: some View {
        NXFlow(spacing: 8, alignment: .center) {
            ForEach(Array(answers.enumerated()), id: \.offset) { index, answer in
                Button { _ = env.handoffs.answer(id, index + 1) } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: answer).font(.system(size: NXType.subhead, weight: index == 0 ? .semibold : .regular))
                        NXCap("\(index + 1)", onInk: index == 0)
                    }
                    .foregroundStyle(index == 0 ? NX.onPrimary : NX.ink)
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .frame(height: 36)
                    .background(index == 0 ? NX.ink : NX.well, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(NXPressable(index == 0 ? .lift : .dim))
                .fixedSize()
            }
        }
    }
}

private struct NXHandoffChip: View {
    let symbol: String
    let title: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: NXGlyph.chip, weight: .medium))
                Text(verbatim: title).font(.system(size: NXType.body, weight: .medium)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(NX.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(NX.well, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(.dim))
        .fixedSize()
        .help(help)
    }
}

/// Tasks it suggests, each behind the + that "Add a step" has. A click adds
/// one to the list. The rest go when this one's done.
private struct NXHandoffSuggested: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let id: UUID
    let tasks: [Handoff.FollowUp]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Suggested tasks")
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.textSecondary)
                .padding(.bottom, 2)
            ForEach(tasks) { item in
                let added = item.taskID != nil
                Button { env.handoffs.add(item.id, of: id) } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Image(systemName: "plus").font(.system(size: NXGlyph.row)).foregroundStyle(NX.textSecondary).opacity(added ? 0 : 1)
                            Circle().strokeBorder(NX.openRing, lineWidth: 1.5).opacity(added ? 1 : 0).scaleEffect(added || !style.slides ? 1 : 0.7)
                        }
                        .frame(width: 18, height: 18)
                        Text(verbatim: item.title)
                            .font(.system(size: NXType.row))
                            .foregroundStyle(added ? NX.ink : NX.textStrong)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if added { Text("Added").font(.system(size: NXType.callout)).foregroundStyle(NX.textSecondary).transition(.opacity) }
                    }
                    .frame(minHeight: 34)
                    .padding(.horizontal, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NXPressable(.well(9)))
                .padding(.horizontal, -9)
                .disabled(added)
                .help("Add it to the list")
                .accessibilityLabel(added ? "Added \(item.title)" : "Add \(item.title)")
            }
        }
        .padding(.top, 2)
    }
}

/// How an agent would go about a task nobody has handed off: the plan, and
/// how much it has to ask. Reading it is enough; H does it.
private struct NXHandoffPlan: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let brief: HandoffBrief

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // The agent H hands it to, whichever one read it.
                Text("\(env.handoffs.agent(for: task).name) could do this")
                    .font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { env.handoffs.dismissSuggestion(task.id) } label: { Image(systemName: "xmark").font(.system(size: NXGlyph.chip, weight: .medium)) }
                    .buttonStyle(NXIconButtonStyle(size: 24, radius: 7, foreground: NX.textSecondary))
                    .help("Don’t suggest this one")
                    .accessibilityLabel("Don’t suggest this one")
                    // Its glyph, not its button, ends where the text does.
                    .padding(.trailing, -6)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(brief.plan.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("\(index + 1)").font(.system(size: NXType.callout)).foregroundStyle(NX.textSecondary).monospacedDigit().frame(width: 12, alignment: .trailing)
                        Text(verbatim: step).font(.system(size: NXType.subhead)).foregroundStyle(NX.textStrong).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if !brief.foot.isEmpty {
                Text(verbatim: brief.foot)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .padding(.leading, 21)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, task.note.isEmpty ? 0 : 18)
        .overlay(alignment: .top) { if !task.note.isEmpty { NXHairline(NX.border) } }
        .transition(NXMotion.appearing(.opacity.combined(with: .offset(y: 6)), style))
    }
}

// MARK: - The foot

/// The card's foot while an agent has the task or has brought it back.
struct NXHandoffFooter: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let handoff: Handoff
    @State private var text = ""
    @FocusState private var writing: Bool

    var body: some View {
        let handoffs = env.handoffs
        let typed = !text.trimmingCharacters(in: .whitespaces).isEmpty
        let canOpen = handoffs.canOpenChat(handoff)
        HStack(spacing: 8) {
            // In its own window it can't be written to or stopped from here.
            if !handoff.background {
                switch handoff.state {
                case .opened, .working:
                    button("Take Back") { handoffs.takeBack(task.id) }
                    Spacer(minLength: 0)
                    button("Complete Task", key: "⌘↵") { handoffs.complete(task.id) }
                case .back:
                    if canOpen { button("Open chat") { handoffs.openChat(task.id) } } else { button("Take Back") { handoffs.takeBack(task.id) } }
                    Spacer(minLength: 0)
                    button("Complete Task", ink: true, key: "⌘↵") { handoffs.complete(task.id) }
                case .needsYou, .stopped:
                    button("Take Back") { handoffs.takeBack(task.id) }
                    Spacer(minLength: 0)
                    if canOpen { button("Open chat", ink: true) { handoffs.openChat(task.id) } }
                    else { button("Complete Task", key: "⌘↵") { handoffs.complete(task.id) } }
                }
            } else if !handoffs.isEnabled(handoff.agent) || !handoffs.isEnabled(.t3) {
                button("Take Back") { handoffs.takeBack(task.id) }
                Spacer(minLength: 0)
                button("Agent Settings…") { handoffs.openSettings() }
            } else if handoff.waits || handoff.isWorking && handoff.thread == nil {
                Spacer(minLength: 0)
                button("Take Back") { handoffs.takeBack(task.id) }
            } else if handoff.asksPermission {
                // Only T3 Code can give it.
                button("Stop") { handoffs.takeBack(task.id) }
                Spacer(minLength: 0)
                button("Open T3 Code", ink: true) { handoffs.openChat(task.id) }
            } else if handoff.planExhausted {
                if let at = handoff.hasRoomAt { button("Wait Until \(HandoffWords.until(at, now: .now).capitalizedFirst)") { handoffs.wait(task.id) } }
                else { button("Try Again") { handoffs.tryAgain(task.id) } }
                Spacer(minLength: 0)
                if let other = handoffs.other(than: handoff.agent) { button("Hand to \(other.name)", ink: true) { handoffs.pass(task.id, to: other) } }
            } else if handoff.state == .stopped, handoff.thread == nil {
                button("Take Back") { handoffs.takeBack(task.id) }
                Spacer(minLength: 0)
                button("Try Again", ink: true) { handoffs.tryAgain(task.id) }
            } else {
                field(typed: typed)
                    .disabled(!handoffs.canReply(to: handoff))
                switch handoff.state {
                case .opened, .working: button("Stop") { handoffs.takeBack(task.id) }.help("Stops it and gives the task back. Its work so far stays where it is")
                case .back: button("Complete Task", ink: !typed, key: "⌘↵") { handoffs.complete(task.id) }
                case .stopped: button("Try Again", ink: !typed) { handoffs.tryAgain(task.id) }
                case .needsYou: EmptyView()
                }
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { NXHairline(NX.border) }
        .onChange(of: handoffs.replyRequest, initial: true) { _, request in
            guard let request, request.assignment == handoff.id else { return }
            DispatchQueue.main.async {
                guard request.recent, handoffs.replyRequest == request, env.workbench.inspectedTaskID == task.id,
                      handoffs.canReply(to: handoff) else { return }
                writing = true
            }
        }
        .onChange(of: writing) { _, focused in replyFocus(focused) }
        .onDisappear { replyFocus(false) }
    }

    private func replyFocus(_ focused: Bool) {
        let handoffs = env.handoffs
        if focused { handoffs.writingReply = handoff.id }
        else if handoffs.writingReply == handoff.id { handoffs.writingReply = nil }
        if handoffs.replyRequest?.assignment == handoff.id { handoffs.replyRequest = nil }
    }

    private var prompt: String {
        switch handoff.state {
        case .opened, .working: "Message \(handoff.agent.name)…"
        case .back: "Ask for a change…"
        case .needsYou: handoff.answers.isEmpty ? "Answer…" : "Or say something else…"
        case .stopped: "Tell it how to go on…"
        }
    }

    private func field(typed: Bool) -> some View {
        HStack(spacing: 6) {
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(NX.textSecondary))
                .textFieldStyle(.plain)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.ink)
                .focused($writing)
                .accessibilityIdentifier("handoff.message")
                .help("Send a message to this agent in the same chat")
                .onSubmit(send)
                .onExitCommand { writing = false }
            if env.handoffs.sendingReplies.contains(handoff.id) {
                NXHandoffRing(working: true, yours: false, size: 16).padding(.trailing, 5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sending message")
            } else if typed {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: NXGlyph.chip, weight: .bold))
                        .foregroundStyle(NX.onPrimary)
                        .frame(width: 26, height: 26)
                        .background(NX.primaryButton, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.lift))
                .accessibilityLabel("Send to \(handoff.agent.name)")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else if !writing {
                NXToolKey("H", height: 20).padding(.trailing, 5)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 5)
        .frame(height: 36)
        .background(NX.well, in: Capsule())
        .overlay { if writing { Capsule().strokeBorder(NX.ink(0.35), lineWidth: 1) } }
        .animation(NXMotion.state(style), value: typed)
        .contentShape(Capsule())
        .onTapGesture {
            guard !writing else { return }
            env.handoffs.replyRequest = .init(assignment: handoff.id)
            writing = true
        }
    }

    private func send() {
        let words = text
        guard !words.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard env.handoffs.item(of: task)?.id == handoff.id else { return }
        env.handoffs.reply(task.id, words) {
            if text == words { text = "" }
            writing = false
        }
    }

    private func button(_ title: String, ink: Bool = false, key: String? = nil, action: @escaping () -> Void) -> some View {
        NXHandoffButton(title: title, ink: ink, key: key, action: action)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct NXHandoffButton: View {
    let title: String
    var ink = false
    var key: String?
    var height: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: NXType.body, weight: .semibold))
                if let key { NXCap(key, height: 20, onInk: ink) }
            }
            .foregroundStyle(ink ? NX.onPrimary : NX.ink)
            .padding(.leading, 14)
            .padding(.trailing, key == nil ? 14 : 9)
            .frame(height: height)
            .background(ink ? NX.primaryButton : NX.well, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(ink ? .lift : .dim))
        .fixedSize()
    }
}

/// Beside Focus: do it yourself, or hand it to whoever had the last one. How
/// is ⇧H, or the toast's Change.
struct NXHandButton: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block

    var body: some View {
        let handoffs = env.handoffs
        if handoffs.offers(task) {
            let agent = handoffs.agent(for: task)
            Button { handoffs.handOff([task.id]) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.right").font(.system(size: NXGlyph.sparkle, weight: .semibold))
                    Text("Hand to \(agent.name)").font(.system(size: NXType.body, weight: .semibold))
                }
                .foregroundStyle(NX.ink)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(NX.well, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.dim))
            .fixedSize()
            .help("Hand to \(agent.name)  H")
        }
    }
}
