//
//  OLDock.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C20 Dock

/// Five icons share one 60 pt glass capsule. The separate
/// ink + adds a task where you are, or listens while held. VoiceOver
/// reads each tab by name ("Today, 44% done") and the + as "Add here. Hold
/// to speak", or "New task in Weekend in Kyoto" on that list's page.
struct OLDock: View {
    @Binding var tab: PhoneTab
    /// Today's progress, 0…1, which its tab's ring draws.
    var todayProgress: Double
    var captureLabel = "New task"
    /// Tapping the tab on show: back to its root.
    var reselect: (PhoneTab) -> Void = { _ in }
    var captureByVoice: (() -> Void)?
    /// A long press on Today's ring opens Activity.
    var holdToday: (() -> Void)?
    let capture: () -> Void
    /// The + held and dragged (`PhoneMagicPlus`).
    var plus = OLDockPlus()
    @Namespace private var namespace
    @Environment(\.olStyle) private var style
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var capturePressed = false

    /// How far the tab on show's well sits in from the dock's edge, on
    /// every side.
    static let wellInset: CGFloat = 6
    /// The well's outline: the ink, quietened so the icon inside leads.
    static let wellOpacity = 0.55

    static let gap: CGFloat = 12

    /// On a narrow screen bring the dock closer to the edges to keep
    /// all five touch targets at least 44 pt wide beside the +.
    static func gutter(in width: CGFloat) -> CGFloat {
        let fixed = OLMetrics.dockHeight + gap + wellInset * 2 + 44 * CGFloat(PhoneTab.allCases.count)
        return min(OLMetrics.gutter, max(0, (width - fixed) / 2))
    }

    var body: some View {
        GeometryReader { proxy in
            controls
                .padding(.horizontal, Self.gutter(in: proxy.size.width))
        }
        .frame(height: OLMetrics.dockHeight)
    }

    private var controls: some View {
        HStack(spacing: Self.gap) {
            if plus.dragging {
                inboxZone
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
                Spacer(minLength: 0)
            } else {
                tabBar
                    .transition(.opacity)
            }
            captureButton
                // The + itself follows the finger meanwhile.
                .opacity(plus.dragging ? 0 : 1)
        }
        .overlay(alignment: .top) {
            if plus.dragging {
                Text("Let go between tasks to add one there · on a list’s left edge for a heading")
                    .font(.footnote)
                    .foregroundStyle(OL.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, OLMetrics.gutter + 4)
                    .fixedSize(horizontal: false, vertical: true)
                    // Standing on the dock's top, 16 pt over it.
                    .frame(height: 0, alignment: .bottom)
                    .offset(y: -16)
                    .transition(.opacity)
                    .accessibilityIdentifier("dock.dragHint")
            }
        }
        .animation(style.fading(OLStyle.snappy), value: plus.dragging)
        .olHaptic(.selection, trigger: tab)
        .olHaptic(.selection, trigger: plus.inboxTargeted) { _, on in on }
    }

    /// "Drop for Inbox", in the tabs' place while the + is dragged: a dashed
    /// capsule that fills as the + comes over it.
    private var inboxZone: some View {
        HStack(spacing: 10) {
            OLTrayGlyph().frame(width: 20, height: 20)
            Text("Drop for Inbox").font(.subheadline.weight(.medium))
        }
        .foregroundStyle(OL.ink)
        .padding(.horizontal, 20)
        .frame(height: OLMetrics.dockHeight)
        .background {
            Capsule(style: .continuous)
                .fill(OL.Tint.glass.color.opacity(plus.inboxTargeted ? 1 : 0.85))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(plus.inboxTargeted ? OL.ink : OL.lineStrong.opacity(0.8),
                                      style: StrokeStyle(lineWidth: 1.5, dash: plus.inboxTargeted ? [] : [4, 4]))
                }
        }
        .scaleEffect(plus.inboxTargeted && !style.reduceMotion ? 1.04 : 1, anchor: .leading)
        .animation(style.fading(OLStyle.snappy), value: plus.inboxTargeted)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { plus.reportInbox($0) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dock.dropInbox")
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PhoneTab.allCases) { item in
                tabButton(item)
            }
        }
        // The same inset as above and below, so the end tabs' wells sit
        // concentric with the dock's ends.
        .padding(Self.wellInset)
        .frame(height: OLMetrics.dockHeight)
        .background { OLGlassCapsule(fill: OL.Tint.dock, rim: OL.Tint.dockRim) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityLabel("Main")
        // A tab changed from elsewhere (a link, the Inbox from Today) moves
        // the well too, not only a tap on it.
        .animation(style.fading(OLStyle.snappy), value: tab)
    }

    private func tabButton(_ item: PhoneTab) -> some View {
        let isOn = tab == item
        return Button {
            if isOn { reselect(item) } else {
                // The well slides to the tab picked; under Reduce Motion it
                // cross-fades there.
                withAnimation(style.fading(OLStyle.snappy)) { tab = item }
            }
        } label: {
            icon(for: item)
                .foregroundStyle(isOn ? OL.ink : OL.icon)
                // The tab's whole share of the dock, inset alike all round.
                .frame(minWidth: 44, maxWidth: .infinity)
                .frame(height: OLMetrics.dockHeight - Self.wellInset * 2)
                .background {
                    if isOn {
                        let well = Capsule(style: .continuous)
                            .strokeBorder(OL.ink.opacity(contrast == .increased ? 1 : Self.wellOpacity),
                                          lineWidth: contrast == .increased ? 2 : 1.5)
                        // Slides between the tabs; under Reduce Motion the
                        // old one fades out as the new one fades in.
                        if style.reduceMotion {
                            well.transition(.opacity)
                        } else {
                            well.matchedGeometryEffect(id: "tab", in: namespace)
                        }
                    }
                }
                .contentShape(.rect)
                .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(item == .today ? "\(Int((todayProgress * 100).rounded()))% done" : "")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("dock.\(item.rawValue)")
        .modifier(TodayRingHold(isToday: item == .today, hold: holdToday))
        // The dock keeps its size at every text size; a long press shows
        // the tab large, as the system tab bar does.
        .accessibilityShowsLargeContentViewer {
            Label(item.title, systemImage: item.symbol)
        }
    }

    @ViewBuilder private func icon(for item: PhoneTab) -> some View {
        switch item {
        case .today:
            OLProgressGlyph(progress: todayProgress)
                .frame(width: 22, height: 22)
        case .inbox, .upcoming:
            Image(systemName: item.symbol)
                .font(.system(size: 19, weight: .medium))
        case .lists:
            Image(systemName: item.symbol)
                .font(.system(size: 19, weight: .semibold))
        case .calendar:
            OLCalendarGlyph()
                .frame(width: 22, height: 22)
        }
    }

    private var captureButton: some View {
        ZStack {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(OL.onAccent)
                .frame(width: OLMetrics.dockHeight, height: OLMetrics.dockHeight)
                .contentShape(.circle)
                .accessibilityHidden(true)
            OLCaptureButton(label: captureLabel, isPressed: $capturePressed, sayTasks: captureByVoice,
                            drag: plus.handlers, actions: plus.actions, typeTask: capture)
        }
        .frame(width: OLMetrics.dockHeight, height: OLMetrics.dockHeight)
        .background {
            Circle().fill(OL.accent).olShadow(.fab)
                // Held, it lifts: 1.08 and the lifted shadow.
                .shadow(color: OL.Pair.ink.color.opacity(plus.lifted ? 0.35 : 0), radius: 20, y: 22)
        }
        .scaleEffect(plus.lifted && !style.reduceMotion ? 1.08 : capturePressed && !style.reduceMotion ? 0.96 : 1)
        .opacity(capturePressed && !plus.lifted ? 0.9 : 1)
        .animation(style.animation(OLStyle.press), value: capturePressed)
        .animation(style.fading(OLStyle.bouncy), value: plus.lifted)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { plus.reportHome($0) }
    }
}

/// The + as the dock draws it while it's held and dragged (`PhoneMagicPlus`).
struct OLDockPlus {
    var lifted = false
    var dragging = false
    /// Over "Drop for Inbox".
    var inboxTargeted = false
    var handlers: OLPlusDragHandlers?
    /// VoiceOver's way to what dragging does.
    var actions: [OLPlusAction] = []
    var reportHome: (CGRect) -> Void = { _ in }
    var reportInbox: (CGRect) -> Void = { _ in }
}

/// The + following the finger (`PhoneMagicPlus`): 64 pt of ink at 1.08,
/// with the lifted shadow; settling as it springs home.
struct OLFloatingPlus: View {
    var returning = false
    @Environment(\.olStyle) private var style

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(OL.onAccent)
            .frame(width: 64, height: 64)
            .background {
                Circle().fill(OL.accent)
                    .shadow(color: OL.Pair.ink.color.opacity(0.35), radius: 20, y: 22)
            }
            .scaleEffect(returning || style.reduceMotion ? 60.0 / 64 : 1.08)
            .accessibilityHidden(true)
    }
}

/// Today's tab held: Activity, with a tick, ahead of the tab's tap.
private struct TodayRingHold: ViewModifier {
    let isToday: Bool
    let hold: (() -> Void)?
    @State private var held = 0

    func body(content: Content) -> some View {
        if isToday, let hold {
            content
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    held += 1
                    hold()
                })
                .olHaptic(.selection, trigger: held)
                .accessibilityAction(named: "Activity", hold)
        } else {
            content
        }
    }
}

/// A ring with a pie inside it, how far the day (or a list) has gone, as
/// the canvas draws Today's tab, each list and the app icon: a ring 2 pt
/// thick (2.4 on a list's 30 pt title) inset by its width, round a pie that
/// fills clockwise from the top and stops a ring's width and a point inside
/// the ring's centre line. The pie springs to a new share as tasks finish, and with
/// `drawsIn` fills from nothing (or from `drawsFrom`) the first time it
/// shows. A large ring (First launch's and All done's) gives its own `line`,
/// as those artboards draw it. Takes its colour from the foreground style.
struct OLProgressGlyph: View {
    let progress: Double
    var drawsIn = false
    var drawsFrom: Double = 0
    var line: CGFloat?
    @Environment(\.olStyle) private var style
    /// Drawn in, or never to be: `drawsIn` counts only as it first shows.
    @State private var hasAppeared: Bool

    init(progress: Double, drawsIn: Bool = false, drawsFrom: Double = 0, line: CGFloat? = nil) {
        self.progress = progress
        self.drawsIn = drawsIn
        self.drawsFrom = drawsFrom
        self.line = line
        _hasAppeared = State(initialValue: !drawsIn)
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = line ?? (side <= 28 ? 2 : side * 0.08)
            let radius = side / 2 - line
            ZStack {
                Circle()
                    .stroke(lineWidth: line)
                    .frame(width: radius * 2, height: radius * 2)
                OLPie(share: min(1, max(0, drawsIn && !hasAppeared ? drawsFrom : progress)))
                    .frame(width: max(0, radius - line - 1) * 2, height: max(0, radius - line - 1) * 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(style.animation(OLStyle.snappy), value: progress)
        .onAppear {
            guard drawsIn, !hasAppeared else { return }
            withAnimation(style.animation(OLStyle.smooth.delay(0.08))) { hasAppeared = true }
        }
        .accessibilityHidden(true)
    }
}

/// A pie from the top, clockwise, its share animatable.
nonisolated struct OLPie: Shape {
    var share: Double

    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard share > 0 else { return Path() }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: min(rect.width, rect.height) / 2, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * min(1, share)), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// The canvas's calendar: a rounded page, its top rule and two rings, 2 pt
/// strokes on a 24-unit square.
struct OLCalendarGlyph: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            var path = Path(roundedRect: CGRect(x: 3 * scale, y: 4 * scale, width: 18 * scale, height: 17 * scale),
                            cornerRadius: 3 * scale)
            for (from, to) in [((3.0, 9.0), (21.0, 9.0)), ((8.0, 2.0), (8.0, 6.0)), ((16.0, 2.0), (16.0, 6.0))] {
                path.move(to: CGPoint(x: from.0 * scale, y: from.1 * scale))
                path.addLine(to: CGPoint(x: to.0 * scale, y: to.1 * scale))
            }
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The canvas's glass for what floats: a translucent fill over the system's
/// blur, a 1 pt rim, and the float shadow, in a capsule (the dock) or a
/// circle (a page's round buttons).
struct OLGlassCapsule: View {
    var fill: OLTint = OL.Tint.glass
    var rim: OLTint = OL.Tint.glassRim
    var shadow: OLShadow? = .float

    var body: some View {
        Capsule(style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay { Capsule(style: .continuous).fill(fill.color) }
            .overlay { Capsule(style: .continuous).strokeBorder(rim.color, lineWidth: 1) }
            .modifier(OptionalShadow(shadow: shadow))
    }

    private struct OptionalShadow: ViewModifier {
        let shadow: OLShadow?

        func body(content: Content) -> some View {
            if let shadow { content.olShadow(shadow) } else { content }
        }
    }
}

// MARK: - C21 Bottom action docks

/// A screen's own row of actions where the dock would be: Task detail's
/// Trash and Start working, Triage's buttons, Working's controls. 20 pt
/// gutters, just above the home indicator.
struct OLActionDock<Content: View>: View {
    /// In the dock's place, 28 pt above the screen's edge (Task detail's);
    /// otherwise just above the home indicator (Triage's, Working's).
    var dropsLikeTheDock = false
    @ViewBuilder var content: Content
    @Environment(\.olDockDrop) private var dockDrop
    @Environment(OLScreenBars.self) private var screenBars: OLScreenBars?
    @State private var id = UUID()

    init(dropsLikeTheDock: Bool = false, @ViewBuilder content: () -> Content) {
        self.dropsLikeTheDock = dropsLikeTheDock
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, OLMetrics.gutter)
            .padding(.bottom, dropsLikeTheDock ? 0 : 8)
            // How tall it stands, for the tray to rise above it: at the
            // accessibility sizes Triage's named discs are twice the
            // 64 pt the tray otherwise allows for.
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { screenBars?.report(id, $0) }
            .onDisappear { screenBars?.report(id, nil) }
            .offset(y: dropsLikeTheDock ? dockDrop : 0)
            .frame(maxWidth: OLMetrics.paperWidth)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - C22 Bulk bar

/// Select's actions in the dock's place: a 64 pt `floatingBar` capsule, a
/// warm dark in both appearances, with five 22 pt white icons.
struct OLBulkBar: View {
    struct Action: Identifiable {
        let symbol: String
        let label: String
        var isEnabled = true
        let perform: () -> Void
        var id: String { label }
    }

    let actions: [Action]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                Button(action: action.perform) {
                    Image(systemName: action.symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(OL.onTray)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(.rect)
                }
                // Disabled, the press style dims it.
                .buttonStyle(OLPressStyle())
                .disabled(!action.isEnabled)
                .accessibilityLabel(action.label)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: OLMetrics.dockHeight)
        .background { Capsule(style: .continuous).fill(OL.floatingBar).olShadow(.float) }
        .padding(.horizontal, OLMetrics.gutter)
        .frame(maxWidth: OLMetrics.paperWidth)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for selected tasks")
    }
}

// MARK: - C23 Sheet chrome

/// The capture sheet's top: Cancel and a primary button. Present with
/// `.olSheet()`. With a keyboard, Esc cancels and ⌘↩ confirms; Return stays
/// the field's.
struct OLSheetHeader: View {
    var cancelTitle = "Cancel"
    let confirmTitle: String
    var canConfirm = true
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        HStack {
            Button(cancelTitle, action: cancel).buttonStyle(.olLink())
                .keyboardShortcut(.cancelAction)
            Spacer()
            Button(confirmTitle, action: confirm)
                .buttonStyle(.ol(.primary, size: .small))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canConfirm)
                // Back in to the gutter the Cancel link reaches out of.
                .padding(.trailing, 10)
        }
        .padding(.horizontal, -10)
        .padding(.top, 6)
    }
}

extension View {
    /// The design's sheet: white (`OL.card`), 30 pt corners, and the
    /// grabber when it can be dragged to another height. A sheet of one
    /// height goes without: a grabber says it resizes (Sheets › iOS,
    /// iPadOS: "Include a grabber in a resizable sheet").
    func olSheet(grabber: Bool = true, mode: OLSurfaceMode = .utility) -> some View {
        presentationBackground(OL.card)
            .presentationCornerRadius(30)
            .presentationDragIndicator(grabber ? .visible : .hidden)
    }
}

// MARK: - C24 Tray

/// The toast (`OneClickDate`'s, DESIGN.md's "toast"): the ink pill, its words
/// in white, and Undo as a round button of white at .14 with the undo
/// arrow; another action ("Open") as a capsule with its word. It rises 12
/// pt and fades in on a spring and leaves fading down (`TrayHost`). At the
/// accessibility sizes the button sits under the words, the pill a
/// rounded card.
struct OLTrayView: View {
    let message: TrayMessage
    let action: () -> Void
    var dismiss: () -> Void = {}
    /// Whether VoiceOver hears it: only the tray in front of everything speaks.
    var announces = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How far it's being swiped down, which it follows; let go short of
    /// dismissing, it settles back.
    @GestureState(resetTransaction: Transaction()) private var pull: CGFloat = 0

    /// Its words and button on their own lines.
    private var stacks: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: stacks ? OLMetrics.cardRadius : 24, style: .continuous)
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: 12) {
                    words
                    if let title = message.actionTitle { button(title, fills: true) }
                }
                .padding(16)
            } else {
                HStack(spacing: 14) {
                    words
                    if let title = message.actionTitle { button(title, fills: false) }
                }
                .padding(.leading, 18)
                .padding(.trailing, message.actionTitle == nil ? 18 : 6)
                .padding(.vertical, 6)
                .frame(minHeight: 48)
            }
        }
        .background { shape.fill(OL.tray).shadow(color: .black.opacity(0.25), radius: 20, y: 18) }
        // A hairline to hold its edge on the dark ground.
        .overlay { shape.strokeBorder(OL.onTray.opacity(0.06), lineWidth: 1) }
        // It goes down with the finger, a little up against it, and a flick
        // down sends it off however short.
        .offset(y: pull > 0 ? pull : pull / 4)
        .gesture(DragGesture(minimumDistance: 12)
            .updating($pull) { value, pull, _ in pull = value.translation.height }
            .onEnded { value in
                if value.translation.height > 20 || value.predictedEndTranslation.height > 60 { dismiss() }
            })
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityAction(.escape, dismiss)
        .accessibilityIdentifier("tray")
        .onAppear {
            if announces { AccessibilityNotification.Announcement(message.text).post() }
        }
    }

    /// The message: a failure's glyph before it, and at the accessibility
    /// sizes the task it names cut to a line between the words around it.
    private var words: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if message.tone == .danger {
                Image(systemName: message.icon ?? "exclamationmark.circle")
                    .foregroundStyle(OL.onTray)
                    .accessibilityHidden(true)
            }
            if stacks, let quoted = message.quoted {
                VStack(alignment: .leading, spacing: 2) {
                    if !quoted.lead.isEmpty { Text(quoted.lead) }
                    // The closing mark stays when the name is cut.
                    HStack(spacing: 0) {
                        Text("“\(quoted.name)").lineLimit(1)
                        Text("”").layoutPriority(1)
                    }
                    if !quoted.tail.isEmpty { Text(quoted.tail) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(message.text)
                .accessibilityAddTraits(.isStaticText)
            } else {
                Text(message.text)
                    .lineLimit(stacks ? nil : 2)
            }
        }
        .font(OLFont.note)
        .foregroundStyle(OL.onTray)
        // The pill hugs its words; stacked, it takes the width.
        .frame(maxWidth: stacks ? .infinity : nil, alignment: .leading)
    }

    /// Undo as the round button with its arrow, or the message's action
    /// as a capsule with its word: beside the words, or the tray's width
    /// under them.
    @ViewBuilder private func button(_ title: String, fills: Bool) -> some View {
        Button(action: action) {
            Group {
                if title == "Undo" && !fills {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(OL.onTray.opacity(0.14), in: .circle)
                } else {
                    Text(title)
                        .font(OLFont.buttonSmall)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 44 : 36)
                        .background(OL.onTray.opacity(0.14), in: .capsule)
                }
            }
            .foregroundStyle(OL.onTray)
            .contentShape(.hoverEffect, .capsule)
            // A 44 pt target round the 36 pt button.
            .padding(fills ? 0 : 4)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(fills ? 0 : -4)
        .accessibilityLabel(title)
        .accessibilityIdentifier("tray.action")
    }
}
