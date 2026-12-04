//
//  NextBars.swift
//  openlist
//

import SwiftUI

/// The dark floating bar that acts on a multi-selection.
struct NXSelectionBar: View {
    @Environment(AppEnvironment.self) private var env

    /// How much of each button fits, e.g. beside the inspector in a narrow window.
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
        .shadow(color: Color(hex: 0x17161A).opacity(0.36), radius: 20, y: 16)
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
                .contentTransition(.numericText())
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
            barButton("Today", icon: "calendar", key: "T", fit: fit) { workbench.schedule(ids, offset: 0) }
            barButton("Tomorrow", icon: "sun.horizon", key: "M", fit: fit) { workbench.schedule(ids, offset: 1) }
            barButton("Plan", icon: "calendar.badge.clock", key: "P", fit: fit) { workbench.plan(ids) }
            barButton("Star", icon: "star", key: "F", fit: fit) { workbench.star(ids) }
            barButton("Trash", icon: "trash", key: "D", hover: Color(red: 1, green: 0.47, blue: 0.47).opacity(0.14), fit: fit) {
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

/// The short-lived confirmation with Undo and an optional destination link.
/// It stays up as one message follows another: the text changes in place and
/// only the drain starts over.
struct NXTray: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let message: TrayMessage

    var body: some View {
        let workbench = env.workbench
        let tint = Self.tint(message.tone)
        HStack(spacing: 10) {
            // The design's 15pt icon line sets a plain message's height; only
            // Undo or a destination's pill makes the tray taller.
            Image(systemName: message.icon)
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(tint)
                .frame(height: 15)
            NXWidthCap(460) {
                Text(message.text)
                    .font(.system(size: NXType.callout, weight: .medium))
                    .lineLimit(2)
            }
            if let destination = message.destination, workbench.offers(destination) {
                Button(destination.label) {
                    workbench.follow(destination)
                    workbench.dismissTray()
                }
                .font(.system(size: NXType.callout, weight: .semibold))
                .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.18), rest: .white.opacity(0.1), radius: 7,
                                                padding: Self.pillPadding, foreground: .white))
            }
            if message.undoable, workbench.canUndo {
                Button("Undo") { workbench.undoLast() }
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .buttonStyle(NXHoverButtonStyle(hover: .white.opacity(0.18), rest: .white.opacity(0.1), radius: 7,
                                                    padding: Self.pillPadding, foreground: .white))
                    .help("Undo (⌘Z)")
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .overlay(alignment: .bottomLeading) {
            // Held under the pointer, the countdown stops; it starts over,
            // full, as the pointer leaves.
            if !workbench.trayHeld {
                NXTrayDrain(color: Self.drain(message.tone, style: style), dwell: style.dwell)
                    .id(message.id)
            }
        }
        .onHover { workbench.holdTray($0) }
        // Replaced by the selection bar under the pointer, it hears no exit.
        .onDisappear { workbench.holdTray(false) }
        .environment(\.colorScheme, .dark)
        // Outside the dark scheme, so the surface follows the window's appearance.
        .background(NX.inverse)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .shadow(color: Color(hex: 0x17161A).opacity(0.34), radius: 17, y: 14)
        // A new message swaps in without animating the tray's size.
        .animation(nil, value: message.id)
    }

    /// The design's 6/9 pill around its 600 12/1 text, fitted over SwiftUI's
    /// taller line, so a tray with one is 40pt.
    private static let pillPadding: EdgeInsets = {
        let vertical = 6 + (NXType.callout - NX.lineHeight(NXType.callout)) / 2
        return EdgeInsets(top: vertical, leading: 9, bottom: vertical, trailing: 9)
    }()

    /// The drain takes the saturated tone, not the icon's pastel. An accent
    /// message's drain is progress, so a hue shows there; Neutral's is a
    /// light line on the tray, the neutral one the design's dark ink, barely
    /// there.
    static func drain(_ tone: TrayTone, style: NextStyle) -> Color {
        switch tone {
        case .green: Color(hex: 0x2F9E6E)
        case .red: Color(hex: 0xC03A42)
        case .amber: Color(hex: 0x8E8E93)
        case .accent: style.accentChoice == .neutral ? Color.white.opacity(0.45) : style.accent
        case .neutral: Color(hex: 0x17161A, opacity: 0.6)
        }
    }

    /// The icon's colour: status keeps its pastel hue, and everything else,
    /// an accent message's too, is the tray's soft white.
    static func tint(_ tone: TrayTone) -> Color {
        switch tone {
        case .green: Color(hex: 0x6FD3A4)
        case .red: Color(hex: 0xFF8A8A)
        case .amber: Color.white.opacity(0.7)
        case .accent, .neutral: Color.white.opacity(0.7)
        }
    }
}

/// The 2pt bar that empties over the dwell. The tray gives each message a new
/// one, so the drain starts over while the tray stays put.
private struct NXTrayDrain: View {
    let color: Color
    let dwell: Double
    @State private var drained = false

    var body: some View {
        GeometryReader { geo in
            Rectangle().fill(color)
                .frame(width: geo.size.width, height: 2)
                .scaleEffect(x: drained ? 0 : 1, y: 1, anchor: .leading)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear { withAnimation(.linear(duration: dwell)) { drained = true } }
    }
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
/// never shows it. Beside the inspector or in a narrow window it drops its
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
        .shadow(color: Color(hex: 0x17161A).opacity(0.34), radius: 17, y: 14)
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
        // The design's barIn, at its own speed whatever the Motion setting.
        // Each bar goes at once, as the design's leave with their state.
        .animation(NX.ease(220), value: hasSelection)
        .animation(NX.ease(200), value: workbench.tray == nil)
        .animation(NX.ease(160), value: workbench.showsGoHint)
        .padding(.bottom, 26)
        // The tray rises and drains away without a sound, so VoiceOver hears
        // each message, even one a selection bar keeps off screen.
        .onChange(of: workbench.tray?.id) {
            guard let tray = workbench.tray, NSApp.isActive else { return }
            let undo = tray.undoable && workbench.canUndo ? ". Undo with Command-Z" : ""
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: tray.text + undo, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    /// The design's barIn as a bar shows, or a fade with Reduce Motion; none as it goes.
    private var barTransition: AnyTransition {
        .asymmetric(insertion: style.slide(.offset(y: 10).combined(with: .scale(scale: 0.97)).combined(with: .opacity)),
                    removal: .identity)
    }
}
