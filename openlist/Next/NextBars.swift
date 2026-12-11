//
//  NextBars.swift
//  openlist
//

import SwiftUI

/// The dark floating bar that acts on a multi-selection.
struct NXSelectionBar: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    /// How much of each button fits, e.g. beside the details card in a narrow window.
    private enum Fit { case titles, icons }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(.titles)
            bar(.icons)
        }
        .foregroundStyle(.white)
        .padding(6)
        .environment(\.colorScheme, .dark)
        // Outside the dark scheme, so the surface follows the window's appearance.
        .background(NX.inverse, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .shadow(color: NX.overlayShadow, radius: 20, y: 16)
    }

    /// The selected rows the current screen shows, in screen order: what the
    /// bar counts and acts on, and whether it shows at all.
    static func selected(_ workbench: Workbench) -> [UUID] {
        workbench.visibleIDs.filter(workbench.selection.contains)
    }

    private func bar(_ fit: Fit) -> some View {
        let workbench = env.workbench
        // The buttons act on the rows the count was taken from, so the two
        // agree even if rows leave the screen before the bar is drawn again.
        let ids = Self.selected(workbench)
        let count = ids.count
        return HStack(spacing: 2) {
            Text("\(count)")
                .font(.system(size: NXType.callout, weight: .bold))
                .monospacedDigit()
                .contentTransition(NXMotion.number(style))
                .frame(minWidth: 22, minHeight: 22)
                .padding(.horizontal, count > 9 ? 6 : 0)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(.trailing, fit == .icons ? 4 : 0)
                .accessibilityLabel("\(count) selected")
            if fit != .icons {
                Text("selected")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .padding(.leading, 6)
                    .padding(.trailing, 10)
                    .accessibilityHidden(true)
            }
            divider
            barButton("Done", icon: "checkmark.circle", key: "E", fit: fit) { workbench.complete(ids) }
            // Off when every task picked is done, whose date can't change.
            let schedules = workbench.canSchedule(workbench.tasks(ids))
            barButton("Today", icon: "calendar", key: "T", fit: fit) { workbench.schedule(ids, offset: 0) }
                .disabled(!schedules)
                .opacity(schedules ? 1 : 0.4)
            barButton("Tomorrow", icon: "sun.horizon", key: "M", fit: fit) { workbench.schedule(ids, offset: 1) }
                .disabled(!schedules)
                .opacity(schedules ? 1 : 0.4)
            barButton("Plan", icon: "calendar.badge.clock", key: "P", fit: fit) { workbench.plan(ids) }
            barButton("Flag", icon: "flag", key: "F", fit: fit) { workbench.star(ids) }
            barButton("Trash", icon: "trash", key: "⌫", hover: Color.white.opacity(0.14), fit: fit) {
                workbench.trash(ids)
            }
            divider
            Button { workbench.selection = [] } label: {
                Image(systemName: "xmark").font(.system(size: NXType.callout, weight: .semibold))
            }
            .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.1), radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 7),
                                            foreground: .white.opacity(0.7), hoverForeground: .white))
            .help("Clear Selection (Esc)")
            .accessibilityLabel("Clear selection")
        }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    private func barButton(_ title: String, icon: String, key: String, hover: Color = .white.opacity(0.1),
                           fit: Fit, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: NXType.callout, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                if fit != .icons { Text(title).font(.system(size: NXType.callout, weight: .medium)) }
            }
        }
        .buttonStyle(NXHoverButtonStyle(hover: hover, radius: 8,
                                        padding: EdgeInsets(top: 7, leading: fit == .icons ? 7 : 9,
                                                            bottom: 7, trailing: fit == .icons ? 7 : 9),
                                        foreground: .white))
        .help("\(title) (\(key))")
        .accessibilityLabel(title)
    }
}

/// The short-lived confirmation, the 2030 toast: a dark pill with what
/// happened, an optional jump, and a round Undo. It stays up as one message
/// follows another: the text changes in place, and it stays while the
/// pointer rests on it.
struct NXTray: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let message: TrayMessage
    /// The Undo it showed while it was the tray, kept as it leaves, so it
    /// fades as it was rather than redrawn narrower without it.
    @State private var undid = false

    var body: some View {
        let workbench = env.workbench
        let current = workbench.tray?.id == message.id
        let live = message.undoable && workbench.canUndo
        let undoes = current ? live : undid
        HStack(spacing: 14) {
            NXWidthCap(460) {
                Text(message.text)
                    .font(.system(size: NXType.subhead))
                    .lineLimit(2)
            }
            if let destination = message.destination, workbench.offers(destination) {
                Button(destination.label) {
                    workbench.follow(destination)
                    workbench.dismissTray()
                }
                .font(.system(size: NXType.body, weight: .semibold))
                .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.22), rest: .white.opacity(0.14), radius: 18,
                                                padding: EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12),
                                                foreground: .white))
            }
            if undoes {
                Button { workbench.undoLast() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: NXGlyph.row, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo")
            }
        }
        .foregroundStyle(.white)
        .frame(minHeight: 48)
        .padding(.leading, 18)
        .padding(.trailing, undoes || message.destination != nil ? 6 : 18)
        .onHover { workbench.holdTray($0, for: message.id) }
        // Replaced by the selection bar under the pointer, it hears no exit.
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
/// "Go to", then takes two lines, as the selection bar gives up its words.
struct NXGoHint: View {
    static let stops: [(key: String, title: String)] = [
        ("I", "Inbox"), ("T", "Today"), ("C", "Calendar"), ("A", "Tasks"), ("L", "Lists"), ("H", "Activity"),
    ]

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
    /// The bars' baseline: 26pt up, or over a page's new-task hint line.
    var bottom: CGFloat = 26

    var body: some View {
        let workbench = env.workbench
        // Like its count, the bar goes by the selected rows on screen.
        let hasSelection = !NXSelectionBar.selected(workbench).isEmpty
        // Each bar sits on the 26pt baseline, as the design's `bottom:26px`,
        // so a shorter tray doesn't move while a taller bar leaves.
        // The G hint rises above whichever bar is up rather than taking its
        // place, so the tray's Undo and drain carry on under it.
        let showsSelection = hasSelection && !env.navigator.isCommandPaletteOpen
        let showsBar = showsSelection || workbench.tray != nil && !hasSelection
        VStack(spacing: 0) {
            if workbench.showsGoHint {
                NXGoHint()
                    .padding(.bottom, showsBar ? 10 : 0)
                    .transition(barTransition)
            }
            ZStack(alignment: .bottom) {
                if showsSelection {
                    NXSelectionBar().transition(barTransition)
                } else if let tray = workbench.tray, !hasSelection {
                    NXTray(message: tray).transition(barTransition)
                }
            }
        }
        // The toast and the selection bar rise 12pt and fade in on a
        // spring, and fade down as they go (`NXMotion`).
        .animation(NXMotion.state(style), value: hasSelection)
        .animation(NXMotion.state(style), value: workbench.tray == nil)
        .animation(NX.ease(160), value: workbench.showsGoHint)
        .padding(.bottom, bottom)
        // The tray rises and drains away without a sound, so VoiceOver hears
        // each message, even one a selection bar keeps off screen.
        .onChange(of: workbench.tray?.id) {
            guard let tray = workbench.tray, NSApp.isActive else { return }
            let undo = tray.undoable && workbench.canUndo ? ". Undo with Command-Z" : ""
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
