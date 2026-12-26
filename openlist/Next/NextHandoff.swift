//
//  NextHandoff.swift
//  openlist
//
//  Tasks with coding agents, wherever they show: the ring, who has one and
//  what it needs, Agents at the sidebar's foot, and what a row ends with.
//
//  Where a task sits says whose turn it is. The page is the person's, and
//  Agents is theirs. Only the person ever draws a tick.
//

import SwiftUI

// MARK: - The ring

/// A task's ring while an agent has it: an ink arc going round, which closes
/// when it's the person's turn.
struct NXHandoffRing: View {
    @Environment(\.nextStyle) private var style
    @Environment(\.controlActiveState) private var activeState
    let handoff: Handoff
    let size: CGFloat
    private static let turn = 2.4

    var body: some View {
        let yours = handoff.isYours, working = handoff.isWorking
        ZStack {
            Circle().strokeBorder(NX.openRing, lineWidth: 1.5)
                .opacity(yours ? 0 : working ? 0.4 : 1)
            // Linear, as timers and progress are; still with Reduce Motion.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !working || !style.slides)) { context in
                Circle().inset(by: yours ? 1 : 0.75)
                    .trim(from: 0, to: working ? 0.28 : yours ? 1 : 0)
                    .stroke(NX.ink, style: StrokeStyle(lineWidth: yours ? 2 : 1.5, lineCap: .round))
                    .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: Self.turn) / Self.turn * 360 - 90))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Who has it and, in ink, what it needs: "Claude Code · Ready to check".
struct NXHandoffSaid: View {
    let handoff: Handoff
    var size = NXType.body

    var body: some View {
        if handoff.isYours {
            Text("\(handoff.agent.name) · \(Text(handoff.line(at: .now)).fontWeight(.medium).foregroundStyle(NX.ink))")
                .font(.system(size: size))
                .foregroundStyle(NX.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

extension NXHandoffSaid {
    /// What VoiceOver says after the title. Never "done": only the person ticks a task off.
    static func spoken(_ handoff: Handoff) -> String { "\(handoff.agent.name), \(handoff.line(at: .now).lowercasedFirst)" }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// The live line, which fades from one step to the next and says when it's
/// been quiet for long.
struct NXHandoffLine: View {
    let handoff: Handoff

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let line = handoff.line(at: context.date)
            Text(line)
                .lineLimit(1)
                .contentTransition(.opacity)
                .animation(NXMotion.fade, value: line)
        }
    }
}

extension HandoffCenter {
    /// A task's own history of who had it: "Handed to Claude Code", with what
    /// it was told while that lasts, and "Back from Claude Code: …".
    func history(of taskID: UUID) -> [NXHistoryLine] {
        guard isOn else { return [] }
        return (past.filter { $0.taskID == taskID } + [live[taskID]].compactMap(\.self)).flatMap { handoff in
            var lines = [NXHistoryLine(id: "handed-\(handoff.id)", text: "Handed to \(handoff.agent.name)" + (handoff.folderName.map { ", in \($0)" } ?? ""),
                                       at: handoff.handedOffAt, detail: handoff.prompt.isEmpty ? nil : handoff.prompt)]
            if let summary = handoff.summary, let at = handoff.summarizedAt {
                lines.append(NXHistoryLine(id: "back-\(handoff.id)", text: "Back from \(handoff.agent.name): \(HandoffText.oneLine(summary, 180))", at: at, detail: summary))
            }
            if handoff.ending == .takenBack, let at = handoff.endedAt {
                lines.append(NXHistoryLine(id: "taken-\(handoff.id)", text: "Taken back from \(handoff.agent.name)", at: at))
            }
            return lines
        }
    }
}

// MARK: - The sidebar

/// The sidebar's foot: agents' tasks that aren't on the page. On Today that's
/// what they're on now, elsewhere what's back too. Nothing while there are none.
struct NXAgentsCorner: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    private static let limit = 3
    /// In the menu bar's panel, whose rows have what's back.
    var open: ((UUID) -> Void)?
    @State private var showsAll = false

    /// The tasks it shows beside `route`, or in the menu bar's panel.
    static func ids(_ env: AppEnvironment, inPanel: Bool = false) -> [UUID] {
        let handoffs = env.handoffs
        guard handoffs.isOn, !handoffs.order.isEmpty else { return [] }
        let tasks = handoffs.order.compactMap { env.store.block(id: $0) }.filter { !$0.isCompleted && env.workbench.closing[$0.id] == nil }
        let away = tasks.map(\.id).filter(handoffs.isAway)
        if inPanel { return away }
        let back = handoffs.back(among: tasks).map(\.id)
        switch env.navigator.route {
        case .today: return away
        case .list(let id): return (back + away).filter { env.store.block(id: $0)?.listID != id }
        default: return back + away
        }
    }

    var body: some View {
        let ids = Self.ids(env, inPanel: open != nil)
        // What needs the person is never behind "2 more".
        let shown = showsAll ? ids : Array(ids.prefix(max(Self.limit, ids.count { env.handoffs.item($0)?.isYours == true })))
        VStack(alignment: .leading, spacing: 1) {
            if !ids.isEmpty {
                Text("Agents")
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .padding(.leading, 10)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                    .transition(.opacity)
                ForEach(shown, id: \.self) { id in
                    // From the page, and back to it.
                    NXAgentsRow(id: id, action: open)
                        .transition(NXMotion.transition(.opacity.combined(with: .offset(x: 28)), style))
                }
                if ids.count > shown.count || showsAll && ids.count > Self.limit {
                    Button(showsAll ? "Show less" : "\(ids.count - shown.count) more") {
                        withAnimation(NXMotion.state(style)) { showsAll.toggle() }
                    }
                    .buttonStyle(NXHoverButtonStyle(hover: .clear, padding: EdgeInsets(top: 4, leading: 36, bottom: 2, trailing: 8),
                                                    foreground: NX.textSecondary, hoverForeground: NX.ink))
                    .font(.system(size: NXType.caption, weight: .medium))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(NXMotion.state(style), value: ids)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Agents")
    }
}

private struct NXAgentsRow: View {
    @Environment(AppEnvironment.self) private var env
    let id: UUID
    var action: ((UUID) -> Void)?
    @State private var hovering = false

    var body: some View {
        if let task = env.store.block(id: id), let handoff = env.handoffs.item(id) {
            let open = env.navigator.openTaskID == id && action == nil
            let focused = env.workbench.focusID == id && action == nil
            let yours = handoff.isYours
            Button { if let action { action(id) } else { env.workbench.inspect(id) } } label: {
                HStack(alignment: .top, spacing: 10) {
                    NXHandoffRing(handoff: handoff, size: 14).frame(width: 16).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.displayTitle)
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.ink)
                            .lineLimit(1)
                        NXHandoffLine(handoff: handoff)
                            .font(.system(size: NXType.caption, weight: yours ? .semibold : .regular))
                            .foregroundStyle(yours ? NX.ink : NX.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
                    // Open, it's white and ringed, as an open row is on a page.
                    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                    ZStack {
                        shape.fill((hovering || focused) && !open ? NX.hoverWell : .clear).animation(NXMotion.hover, value: hovering)
                        shape.fill(NX.rowRaised).overlay(shape.strokeBorder(NX.ink, lineWidth: 1.5)).opacity(open ? 1 : 0)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressStyle())
            .onHover { hovering = $0 }
            .help("\(handoff.agent.name) · \(NXTaskHistory.time(handoff.handedOffAt, now: .now))")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(task.displayTitle)
            .accessibilityValue(NXHandoffSaid.spoken(handoff))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if let action { action(id) } else { env.workbench.inspect(id) } }
            .modifier(NXHandoffActions(taskID: id))
        }
    }
}

/// With the sidebar hidden: a dot on its button when something under Agents
/// waits for the person.
struct NXAgentsDot: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        if NXAgentsCorner.ids(env).contains(where: { env.handoffs.item($0)?.isYours == true }) {
            Circle().fill(NX.ink).frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(NX.ground, lineWidth: 1).padding(-1))
                .accessibilityLabel("An agent needs you")
        }
    }
}

// MARK: - Rows

/// What's back, on Today after what's on now.
struct NXHandoffBackRows: View {
    @Environment(\.nextStyle) private var style
    let tasks: [Block]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(tasks, id: \.id) { task in
                NXTodayRow(task: task, now: now)
                    // The rows part first, then it comes in from the sidebar's side.
                    .transition(NXMotion.transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: -40)).animation(NXMotion.snappy.delay(0.16)),
                        removal: .opacity.combined(with: .offset(x: 70))), style))
            }
        }
        .padding(.top, tasks.isEmpty ? 0 : 14)
        .animation(NXMotion.state(style), value: tasks.map(\.id))
    }
}

/// The end of a row an agent has: what it's doing, or under the pointer, the
/// work it brought back.
struct NXHandoffRowEnd: View {
    @Environment(\.openURL) private var openURL
    let handoff: Handoff
    var tools = false

    var body: some View {
        if !handoff.isYours {
            NXHandoffLine(handoff: handoff)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .padding(.trailing, 4)
        } else if tools, let link = handoff.links.first {
            Button { openURL(link) } label: {
                HStack(spacing: 4) {
                    Text(HandoffLink.title(link))
                    Image(systemName: "arrow.up.right").font(.system(size: NXGlyph.disclosure, weight: .semibold))
                }
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.ink)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable(.well(9)))
            .fixedSize()
            .help(link.absoluteString)
        }
    }
}

/// Hand off, among a row's tools.
struct NXHandoffRowTool: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    var size: CGFloat = 32

    var body: some View {
        let handoffs = env.handoffs
        if handoffs.offers(task) {
            let words = "Hand to \(handoffs.agent(for: task).name)"
            Button { handoffs.handOff([task.id]) } label: {
                Image(systemName: "arrowshape.turn.up.right").font(.system(size: NXGlyph.row))
            }
            .buttonStyle(NXIconButtonStyle(size: size))
            .help("\(words)  H")
            .accessibilityLabel(words)
            .nxToolKey("H")
            .transition(.opacity)
        }
    }
}

/// After the title of a task an agent said it could do, as quiet as the note's
/// glyph, and all a suggestion ever says on a page. It stays put under the
/// pointer, and a click only shows the plan: handing off is H, or Hand to.
struct NXHandoffMark: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    /// Where it goes, for a title that lays out its own marks.
    var placement: NXNoteGlyph.Placement?
    @State private var hovering = false

    var body: some View {
        let words = "\(env.handoffs.agent(for: task).name) could do this"
        Button {
            NXDocumentEditing.end()
            env.workbench.inspect(task.id)
        } label: {
            Image(systemName: "arrowshape.turn.up.right")
                .font(.system(size: NXType.micro, weight: .medium))
                .foregroundStyle(hovering ? NX.ink(0.62) : NX.ink(0.3))
                .frame(width: NXNoteGlyph.box, height: NXNoteGlyph.box)
                .contentShape(.interaction, Rectangle().inset(by: -4))
        }
        .buttonStyle(NXPressStyle())
        .focusable(false)
        .onHover { hovering = $0 }
        .pointerStyle(.link)
        .help(words)
        .accessibilityLabel("\(words). Show its plan")
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
        .offset(x: placement?.x ?? 0, y: placement?.y ?? 0)
        .transition(.opacity)
    }
}

/// The task as VoiceOver's actions have it: the answers an agent offers, and Stop.
struct NXHandoffActions: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let taskID: UUID

    func body(content: Content) -> some View {
        let handoffs = env.handoffs
        content.accessibilityActions {
            if let handoff = handoffs.item(taskID) {
                if handoff.background, handoff.asksQuestion {
                    ForEach(Array(handoff.answers.enumerated()), id: \.offset) { index, answer in
                        Button("Answer: \(answer)") { _ = handoffs.answer(taskID, index + 1) }
                    }
                }
                if !handoff.isYours { Button(handoff.background ? "Stop \(handoff.agent.name)" : "Take Back") { handoffs.takeBack(taskID) } }
                if handoffs.canOpenChat(handoff) { Button("Open Chat") { handoffs.openChat(taskID) } }
            } else if let task = env.store.block(id: taskID), handoffs.offers(task) {
                Button("Hand to \(handoffs.agent(for: task).name)") { handoffs.handOff([taskID]) }
            }
        }
    }
}

/// Where a row is, while its sheet hangs from it.
struct NXHandoffAnchor: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let id: UUID

    func body(content: Content) -> some View {
        content.background {
            if let sheet = env.handoffs.sheet, sheet.ids.first == id, !sheet.isAbove {
                Color.clear.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { env.handoffs.sheetAnchor = $0 }
            }
        }
    }
}
