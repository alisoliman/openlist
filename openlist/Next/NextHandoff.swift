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

import AppKit
import QuartzCore
import SwiftUI

// MARK: - The ring

/// A task's ring while an agent has it: an ink arc going round, which closes
/// when it's the person's turn.
struct NXHandoffRing: View {
    @Environment(\.nextStyle) private var style
    @Environment(\.controlActiveState) private var activeState
    let working: Bool
    let yours: Bool
    let size: CGFloat

    init(handoff: Handoff, size: CGFloat) {
        self.init(working: handoff.isWorking, yours: handoff.isYours, size: size)
    }

    init(working: Bool, yours: Bool, size: CGFloat) {
        self.working = working
        self.yours = yours
        self.size = size
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(NX.openRing, lineWidth: 1.5)
                .opacity(yours ? 0 : working ? 0.4 : 1)
            if working, !yours, style.slides, activeState != .inactive {
                NXHandoffSpinner(size: size).frame(width: size, height: size).allowsHitTesting(false)
            } else if working || yours {
                Circle().inset(by: yours ? 1 : 0.75)
                    .trim(from: 0, to: yours ? 1 : 0.28)
                    .stroke(NX.ink, style: StrokeStyle(lineWidth: yours ? 2 : 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A rotating arc should not ask SwiftUI to lay out the task list every
/// frame. The render server can turn the ink independently of the window.
private struct NXHandoffSpinner: NSViewRepresentable {
    let size: CGFloat

    func makeCoordinator() -> CAShapeLayer {
        let arc = CAShapeLayer()
        arc.fillColor = nil
        arc.lineWidth = 1.5
        arc.lineCap = .round
        arc.strokeEnd = 0.28
        return arc
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.addSublayer(context.coordinator)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let arc = context.coordinator
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.frame = CGRect(x: 0, y: 0, width: size, height: size)
        arc.path = CGPath(ellipseIn: arc.bounds.insetBy(dx: 0.75, dy: 0.75), transform: nil)
        arc.strokeColor = NX.ink.resolve(in: context.environment).cgColor
        if arc.animation(forKey: "turn") == nil {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = Double.pi / 2
            turn.toValue = -1.5 * Double.pi
            turn.duration = 2.4
            turn.repeatCount = .infinity
            arc.add(turn, forKey: "turn")
        }
        CATransaction.commit()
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

/// The title always leads to the full queue. Keep the live rows short so
/// getting more answers never pushes lists or Settings out of the sidebar.
struct NXAgentsCorner: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    static let limit = 3
    /// In the menu bar's panel, whose rows have what's back.
    var open: ((UUID) -> Void)?
    @State private var showsAll = false

    static func ids(_ env: AppEnvironment, inPanel: Bool = false) -> [UUID] {
        guard env.showsAgents else { return [] }
        let handoffs = env.handoffs
        let coding = handoffs.isOn ? handoffs.order : []
        let jobs = env.chatGPT.handoffs.values.sorted { $0.started < $1.started }
        let active = coding + jobs.map(\.request.taskID).filter { !coding.contains($0) }
        let tasks = active.compactMap { env.store.block(id: $0) }
            .filter { !$0.isCompleted && !$0.isTrashed && env.workbench.closing[$0.id] == nil }
        let away = tasks.map(\.id).filter(handoffs.isAway)
        if inPanel { return away }
        let back = handoffs.back(among: tasks).map(\.id)
        let visible: [UUID]
        switch env.navigator.route {
        case .today: visible = away
        case .list(let id): visible = (back + away).filter { env.store.block(id: $0)?.listID != id }
        default: visible = back + away
        }
        // A check never takes ownership of a task. Keep quiet while reading a
        // title in the background, and don't surface a “no match” as work.
        let plans = env.chatGPT.planner.entries.values.filter { entry in
            guard !active.contains(entry.candidate.taskID), env.workbench.closing[entry.candidate.taskID] == nil else { return false }
            switch entry.phase {
            case .checking: return !entry.automatic
            case .noMatch: return false
            case .failed, .proposed: return true
            }
        }.sorted { $0.created > $1.created }
        let needs = plans.filter { $0.brief?.canSend != true }.map(\.candidate.taskID)
        let suggestions = plans.filter { $0.brief?.canSend == true }.map(\.candidate.taskID)
        let returned = visible.filter { !handoffs.isAway($0) }
        let questions = returned.filter { id in
            if let draft = env.chatGPT.handoffs[id] { return !draft.readyToReview }
            return handoffs.item(id)?.state != .back
        }
        return questions + needs + returned.filter { !questions.contains($0) } + visible.filter(handoffs.isAway) + suggestions
    }

    var body: some View {
        let ids = Self.ids(env, inPanel: open != nil)
        let shown = showsAll ? ids : Array(ids.prefix(Self.limit))
        VStack(alignment: .leading, spacing: 1) {
            if open == nil {
                heading
            } else if !ids.isEmpty {
                Text("Agents")
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.textSecondary).padding(.leading, 10).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(shown, id: \.self) { id in
                NXAgentsRow(id: id, action: open)
                    .transition(NXMotion.transition(.opacity.combined(with: .offset(x: 28)), style))
            }
            if ids.count > Self.limit {
                Button(showsAll ? "Show less" : "\(ids.count - shown.count) more") {
                    if open == nil { env.workbench.go(.handoffs) }
                    else { withAnimation(NXMotion.state(style)) { showsAll.toggle() } }
                }
                .buttonStyle(NXHoverButtonStyle(hover: .clear, padding: EdgeInsets(top: 4, leading: 36, bottom: 2, trailing: 8),
                                                foreground: NX.textSecondary, hoverForeground: NX.ink))
                .font(.system(size: NXType.caption, weight: .medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(NXMotion.state(style), value: ids)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Agents")
    }

    private var heading: some View {
        let on = env.navigator.route == .handoffs
        let waiting = env.handoffs.yours + env.chatGPT.planner.entries.values.count {
            if case .proposed(let brief) = $0.phase { return !brief.canSend }
            if case .failed = $0.phase { return true }
            return false
        }
        let working = env.handoffs.away.count
        return Button { env.workbench.go(.handoffs) } label: {
            HStack(spacing: 6) {
                Text("Agents").font(.system(size: NXType.callout, weight: .semibold))
                if waiting > 0 {
                    Text(waiting, format: .number).monospacedDigit()
                        .font(.system(size: NXType.caption, weight: .semibold)).foregroundStyle(NX.onPrimary)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                        .background(NX.ink, in: Capsule()).contentTransition(.numericText())
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: NXGlyph.disclosure, weight: .semibold))
            }
            .foregroundStyle(on ? NX.ink : NX.textSecondary)
            .padding(.horizontal, 10).frame(height: 30)
            .background(on ? NX.ink(0.08) : .clear, in: .rect(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable(.well(9)))
        .help("Show all handoffs")
        .accessibilityLabel("Agents")
        .accessibilityValue("\(waiting) awaiting review or answers, \(working) in progress")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("sidebar.handoffs")
    }
}

private struct NXAgentsRow: View {
    @Environment(AppEnvironment.self) private var env
    let id: UUID
    var action: ((UUID) -> Void)?
    @State private var hovering = false

    private func show() {
        if let action { action(id) } else { env.showAgentTask(id) }
    }

    var body: some View {
        let coding = env.handoffs.item(id)
        let draft = env.chatGPT.handoffs[id].map(HandoffTicket.init) ?? env.chatGPT.planner.entries[id].map(HandoffTicket.init)
        if let task = env.store.block(id: id), coding != nil || draft != nil {
            let open = env.workbench.inspectedTaskID == id && action == nil
            let focused = env.workbench.focusID == id && action == nil
            let yours = coding?.isYours ?? (draft?.group == .needsYou || draft?.group == .ready)
            let pickedUp = draft?.running?.dot.map { $0 == .claimed } ?? true
            let working = coding?.isWorking ?? (draft?.group == .working && pickedUp)
            let detail = draft?.group == .ready ? "Ready to review" : draft?.status ?? ""
            let spoken = coding.map(NXHandoffSaid.spoken) ?? detail
            Button(action: show) {
                HStack(alignment: .top, spacing: 10) {
                    if draft?.group == .suggestions {
                        Image(systemName: "arrowshape.turn.up.right")
                            .font(.system(size: NXGlyph.row)).foregroundStyle(NX.textSecondary).frame(width: 16)
                    } else {
                        NXHandoffRing(working: working, yours: yours, size: 14).frame(width: 16).padding(.top, 1)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.displayTitle).font(.system(size: NXType.body)).foregroundStyle(NX.ink).lineLimit(1)
                        Group {
                            if let coding { NXHandoffLine(handoff: coding) }
                            else { Text(verbatim: detail).lineLimit(1).contentTransition(.opacity).animation(NXMotion.fade, value: detail) }
                        }
                        .font(.system(size: NXType.caption, weight: yours ? .semibold : .regular))
                        .foregroundStyle(yours ? NX.ink : NX.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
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
            .help(coding.map { "\($0.agent.name) · \(NXTaskHistory.time($0.handedOffAt, now: .now))" } ?? detail)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(task.displayTitle)
            .accessibilityValue(spoken)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { show() }
            .modifier(NXHandoffActions(taskID: id))
        }
    }
}

/// With the sidebar hidden: a dot on its button when something under Agents
/// waits for the person.
struct NXAgentsDot: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        if env.handoffs.yours > 0 || env.chatGPT.attentionCount > 0 {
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
        let words = env.chatGPT.planner.entries[task.id]?.brief != nil
            ? "ChatGPT suggested a handoff" : "\(env.handoffs.agent(for: task).name) could do this"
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
