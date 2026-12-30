//
//  NextBars.swift
//  openlist
//

import SwiftUI

/// The select bar (MacDragSelect): a glass capsule at the foot of the page
/// with "3 selected", whose count rolls, then Date (D), Move (L), Flag (!)
/// and Delete (⌫), and esc, which clears the selection. It rises in on a
/// spring as rows are selected and leaves as the selection clears
/// (`NXBottomBars`).
struct NXSelectionBar: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    var compact = false

    /// The bar's foot, 44pt over the window's: MacDragSelect's 28pt in
    /// the page's 16pt inset.
    static let bottom: CGFloat = 44

    /// The selected rows the current screen shows, in screen order: what the
    /// bar counts and acts on, and whether it shows at all.
    static func selected(_ workbench: Workbench) -> [UUID] {
        workbench.visibleIDs.filter(workbench.selection.contains)
    }

    /// Whether it's up: while rows on show are selected.
    static func shows(_ workbench: Workbench, navigator: Navigator) -> Bool {
        !selected(workbench).isEmpty
    }

    var body: some View {
        let workbench = env.workbench
        // The buttons act on the rows the count was taken from, so the two
        // agree even if rows leave the screen before the bar is drawn again.
        let ids = Self.selected(workbench)
        let count = ids.count
        let tasks = workbench.tasks(ids)
        let flagged = !tasks.isEmpty && tasks.allSatisfy(\.isFlagged)
        HStack(spacing: compact ? 2 : 4) {
            Text(compact ? "\(count)" : "\(count) selected")
                .font(.system(size: NXType.subhead, weight: .semibold))
                .foregroundStyle(NX.ink)
                .monospacedDigit()
                .contentTransition(NXMotion.number(style))
                .animation(NXMotion.state(style), value: count)
                .fixedSize()
                .padding(.trailing, compact ? 4 : 8)
                .accessibilityHidden(true)
            // Off when every task picked is done, whose date can't change.
            barButton("Date", icon: "calendar", key: "D") { workbench.openSelectBarDatePanel(ids) }
            .disabled(!workbench.canSchedule(tasks))
            .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.selectBar))
            barButton("Move", icon: "folder", key: "L") { workbench.pickListToMove() }
            barButton(flagged ? "Unflag" : "Flag", icon: flagged ? "flag.fill" : "flag", key: "!") { workbench.star(ids) }
            if env.handoffs.isOn, !env.handoffs.agents.isEmpty {
                barButton("Hand off", icon: "arrowshape.turn.up.right", key: "H") { env.handoffs.handOff(ids) }
            }
            barButton("Delete", icon: "trash", key: "⌫") { workbench.trash(ids) }
            if compact {
                barButton("Clear selection", icon: "xmark", key: "esc") { workbench.clearSelection() }
            } else {
                Rectangle().fill(NX.ink(0.1)).frame(width: 1, height: 20).padding(.horizontal, 6)
                    .accessibilityHidden(true)
                Button { workbench.clearSelection() } label: { NXCap("esc", height: 20) }
                    .buttonStyle(NXPressable(.dim))
                    .help("Clear selection  esc")
                    .accessibilityLabel("Clear selection")
                    .padding(.trailing, 10)
            }
        }
        .padding(.leading, compact ? 12 : 18)
        .padding(.trailing, 6)
        .frame(height: compact ? 40 : 48)
        .background {
            let shape = Capsule()
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.selectBar)
                shape.strokeBorder(NX.selectBarRim, lineWidth: 1)
            }
            .compositingGroup()
            // 0 24px 64px rgba(30,30,60,.22)
            .shadow(color: NX.selectBarShadow, radius: 32, y: 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(count) selected")
    }

    /// Round icon buttons keep their shortcuts in both widths.
    private func barButton(_ title: String, icon: String, key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: NXGlyph.row, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffectsRemoved(!style.slides)
        }
        .buttonStyle(NXIconButtonStyle(size: compact ? 28 : 36, radius: 18, foreground: NX.ink))
        .help("\(title)  \(key)")
        .accessibilityLabel(title)
    }
}

extension NX {
    /// The select bar's glass: white at 92% (the dock's grey in dark mode),
    /// its rim and its lift.
    static let selectBar = dynamicAlpha(light: (0xFFFFFF, 0.92), dark: (0x1C1C1E, 0.92),
                                        increasedLight: (0xFFFFFF, 1), increasedDark: (0x1C1C1E, 1))
    static let selectBarRim = dynamicAlpha(light: (0xFFFFFF, 0.95), dark: (0xFFFFFF, 0.06),
                                           increasedLight: (0x111214, 0.3), increasedDark: (0xFFFFFF, 0.3))
    static let selectBarShadow = dynamicAlpha(light: (0x1E1E3C, 0.22), dark: (0x000000, 0.6))
}

/// The short-lived confirmation, the toast: a dark pill with what
/// happened, an optional jump, and a round Undo. It stays up as one message
/// follows another: the text changes in place, and it stays while the
/// pointer rests on it.
struct NXTray: View {
    @Environment(AppEnvironment.self) private var env
    let message: TrayMessage
    /// The Undo it showed while it was the tray, kept as it leaves, so it
    /// fades as it was rather than redrawn narrower without it.
    @State private var undid = false

    var body: some View {
        let workbench = env.workbench
        let current = workbench.tray?.id == message.id
        let live = workbench.canUndoFromTray(message.id)
        let undoes = current ? live : undid
        HStack(spacing: 14) {
            NXWidthCap(460) {
                Text(message.text)
                    .font(.system(size: NXType.subhead))
                    .lineLimit(2)
            }
            if let destination = message.destination, workbench.offers(destination) {
                Button(destination.label) {
                    guard workbench.tray?.id == message.id else { return }
                    workbench.follow(destination)
                    workbench.dismissTray()
                }
                .font(.system(size: NXType.body, weight: .semibold))
                .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.22), rest: .white.opacity(0.14), radius: 18,
                                                padding: EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12),
                                                foreground: .white))
            }
            // Who has a task and how, before anything starts.
            if undoes, let offer = env.handoffs.trayOffer {
                Button(offer.title) {
                    if workbench.tray?.id == message.id { offer.act() }
                }
                    .font(.system(size: NXType.body, weight: .semibold))
                    .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.22), rest: .white.opacity(0.14), radius: 18,
                                                    padding: EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12),
                                                    foreground: .white))
                    .padding(.trailing, -6)
            }
            if undoes {
                Button { workbench.undoFromTray(message.id) } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: NXGlyph.row, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.14), in: Circle())
                        .overlay { TrayUndoRing(countdown: current ? workbench.trayCountdown : nil) }
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo")
            }
        }
        // A release after a message swap still belongs to the old button.
        .id(message.id)
        .transition(.identity)
        .foregroundStyle(.white)
        .frame(minHeight: 48)
        .padding(.leading, 18)
        .padding(.trailing, undoes || message.destination != nil ? 6 : 18)
        .onHover { workbench.holdTray($0, for: message.id) }
        // Replaced by the select bar under the pointer, it hears no exit.
        .onDisappear { workbench.holdTray(false, for: message.id) }
        .onAppear { undid = live }
        .onChange(of: live) { _, now in if current { undid = now } }
        .environment(\.colorScheme, .dark)
        // Outside the dark scheme, so the surface follows the window's appearance.
        .background(NX.inverse, in: Capsule())
        .shadow(color: NX.toastShadow, radius: 20, y: 18)
        // A new message swaps in without animating the tray's size.
        .animation(nil, value: message.id)
        // Fading out, it takes no clicks: a second click on its Undo would
        // undo something else.
        .allowsHitTesting(current)
    }

}

extension NX {
    /// The toast's shadow, `0 18px 40px rgba(0,0,0,.25)`.
    static let toastShadow = dynamicAlpha(light: (0x000000, 0.25), dark: (0x000000, 0.6))
}

/// Hugs its content like `fixedSize`, but wraps it past `cap` instead of growing.
struct NXWidthCap: Layout {
    let cap: CGFloat
    init(_ cap: CGFloat) { self.cap = cap }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? cap, cap), height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// What G waits for, once it has waited a moment: each screen's key, in
/// sidebar order, on the tray's dark surface. Typed straight on, a chord
/// never shows it. Beside the details card or in a narrow window it drops its
/// "Go to", then takes two lines.
struct NXGoHint: View {
    static let stops: [(key: String, title: String)] = AppRoute.goKeys.map {
        ($0.key.uppercased(), NXPlaces.title($0.route))
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text("Go to")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize()
                stops(Self.stops)
            }
            HStack(spacing: 12) { stops(Self.stops) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) { stops(Array(Self.stops.prefix(3))) }
                HStack(spacing: 12) { stops(Array(Self.stops.suffix(3))) }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .environment(\.colorScheme, .dark)
        .background(NX.inverse, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .shadow(color: NX.overlayShadow, radius: 17, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Go to: " + Self.stops.map { "\($0.key) \($0.title)" }.joined(separator: ", "))
        .onAppear {
            guard NSApp.isActive else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: "Go to: " + Self.stops.map { "\($0.key) \($0.title)" }.joined(separator: ", "),
                           .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    private func stops(_ stops: [(key: String, title: String)]) -> some View {
        ForEach(stops, id: \.key) { stop in
            HStack(spacing: 5) {
                Text(stop.key)
                    .font(NX.mono(NXType.micro, weight: .semibold))
                    .frame(minWidth: 18, minHeight: 18)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(stop.title).font(.system(size: NXType.callout, weight: .medium))
            }
            .fixedSize()
        }
    }
}

/// Where the bottom bars rise from.
struct NXBottomBars: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The tray's baseline: 26pt up, or over a page's new-task hint line.
    var bottom: CGFloat = 26

    var body: some View {
        let workbench = env.workbench
        // Like its count, the bar goes by the selected rows on screen.
        let hasSelection = !NXSelectionBar.selected(workbench).isEmpty
        // The select bar sits 44pt up, as MacDragSelect's `bottom:28px` in
        // the page's 16pt inset, with the hint line risen over it
        // (`NXNewTaskHints`); the tray on its own baseline, so a shorter
        // tray doesn't move while the taller bar leaves.
        // The G hint rises above whichever bar is up rather than taking its
        // place, so the tray's Undo and drain carry on under it.
        let showsSelection = NXSelectionBar.shows(workbench, navigator: env.navigator)
        let showsBar = showsSelection || workbench.tray != nil && !hasSelection
        VStack(spacing: 0) {
            if workbench.showsGoHint {
                NXGoHint()
                    .padding(.bottom, showsBar ? 10 : bottom)
                    .transition(barTransition)
            }
            ZStack(alignment: .bottom) {
                if showsSelection {
                    ViewThatFits(in: .horizontal) {
                        NXSelectionBar()
                        NXSelectionBar(compact: true)
                    }
                    .padding(.horizontal, 8)
                    .padding(.trailing, workbench.inspectedTaskID == nil ? 0 : NXDetailsMetrics.overlap)
                    .padding(.bottom, NXSelectionBar.bottom)
                    .transition(barTransition)
                } else if let tray = workbench.tray, !hasSelection {
                    NXTray(message: tray)
                        .padding(.bottom, bottom)
                        .transition(barTransition)
                }
            }
        }
        // The toast and the select bar rise 12pt and fade in on a spring,
        // and fade down as they go (`NXMotion`).
        .animation(NXMotion.state(style), value: hasSelection)
        .animation(NXMotion.state(style), value: workbench.tray == nil)
        .animation(NX.ease(160), value: workbench.showsGoHint)
        // The tray rises and drains away without a sound, so VoiceOver hears
        // each message, even one a select bar keeps off screen.
        .onChange(of: workbench.tray?.id) {
            guard let tray = workbench.tray, NSApp.isActive else { return }
            let undo = workbench.canUndoFromTray(tray.id) ? ". Undo with Command-Z" : ""
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: tray.text + undo, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    /// Rising 12pt as it fades in, fading down as it goes; a cross-fade with Reduce Motion.
    private var barTransition: AnyTransition {
        NXMotion.transition(.asymmetric(insertion: .offset(y: NXMotion.toastRise).combined(with: .opacity),
                                        removal: .offset(y: NXMotion.toastRise / 2).combined(with: .opacity)), style)
    }
}
