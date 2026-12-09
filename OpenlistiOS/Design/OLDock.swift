//
//  OLDock.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C20 Dock

/// The floating dock (`PhoneToday`'s `nav`): one 60 pt glass capsule with
/// the three places as icons alone (Today as the day's progress ring,
/// Lists, Calendar), the place on show on a well, and beside it the 60 pt
/// ink + that adds a task where you are, or listens while held. VoiceOver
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
    /// A long press on Today's ring: Activity (PLAN.md, "Activity opens from
    /// the Today ring").
    var holdToday: (() -> Void)?
    let capture: () -> Void
    @Namespace private var namespace
    @Environment(\.olStyle) private var style
    @State private var capturePressed = false

    var body: some View {
        HStack(spacing: 12) {
            tabBar
            captureButton
        }
        .padding(.horizontal, OLMetrics.gutter)
        .olHaptic(.selection, trigger: tab)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PhoneTab.allCases) { item in
                tabButton(item)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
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
                .frame(width: 62, height: 48)
                .background {
                    if isOn {
                        let well = Capsule(style: .continuous).fill(OL.Tint.tabSelected.color)
                        // Slides between the tabs; under Reduce Motion the
                        // old one fades out as the new one fades in.
                        if style.reduceMotion {
                            well.transition(.opacity)
                        } else {
                            well.matchedGeometryEffect(id: "tab", in: namespace)
                        }
                    }
                }
                .contentShape(.capsule)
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
        case .lists:
            Image(systemName: "list.bullet")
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
            OLCaptureButton(label: captureLabel, isPressed: $capturePressed, sayTasks: captureByVoice, typeTask: capture)
        }
        .frame(width: OLMetrics.dockHeight, height: OLMetrics.dockHeight)
        .background { Circle().fill(OL.accent).olShadow(.fab) }
        .scaleEffect(capturePressed && !style.reduceMotion ? 0.96 : 1)
        .opacity(capturePressed ? 0.9 : 1)
        .animation(style.animation(OLStyle.press), value: capturePressed)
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
/// the canvas draws Today's tab and each list: a ring 2 pt thick (2.4 on a
/// list's 30 pt title) round a pie that fills clockwise from the top, 3 pt
/// inside it. The pie springs to a new share as tasks finish, and with
/// `drawsIn` fills from nothing the first time it shows. Takes its colour
/// from the foreground style.
struct OLProgressGlyph: View {
    let progress: Double
    var drawsIn = false
    @Environment(\.olStyle) private var style
    @State private var hasAppeared = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side <= 28 ? 2 : side * 0.08
            let radius = side / 2 - line
            ZStack {
                Circle()
                    .stroke(lineWidth: line)
                    .frame(width: radius * 2, height: radius * 2)
                OLPie(share: drawsIn && !hasAppeared ? 0 : min(1, max(0, progress)))
                    .frame(width: max(0, radius - 3) * 2, height: max(0, radius - 3) * 2)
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
    @Environment(\.olActionDockHeight) private var reportHeight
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
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { reportHeight?(id, $0) }
            .onDisappear { reportHeight?(id, nil) }
            .offset(y: dropsLikeTheDock ? dockDrop : 0)
            .frame(maxWidth: OLMetrics.paperWidth)
            .frame(maxWidth: .infinity)
    }
}

extension EnvironmentValues {
    /// Where a screen's `OLActionDock` says how tall it is (nil as it
    /// goes), so the host's tray can sit above it (`TrayHost`'s callers).
    @Entry var olActionDockHeight: (@MainActor (UUID, CGFloat?) -> Void)?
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

/// A short-lived status panel with a labeled action and a countdown. At
/// accessibility sizes the action sits below the message.
struct OLTrayView: View {
    let message: TrayMessage
    let action: () -> Void
    var dismiss: () -> Void = {}
    /// Whether VoiceOver hears it: only the tray in front of everything speaks.
    var announces = true
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var drained = false
    /// How far it's being swiped down, which it follows; let go short of
    /// dismissing, it settles back.
    @GestureState(resetTransaction: Transaction()) private var pull: CGFloat = 0

    /// Its words and button on their own lines.
    private var stacks: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous)
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: 12) {
                    words
                    if let title = message.actionTitle { button(title, fills: true) }
                }
                .padding(16)
            } else {
                HStack(spacing: 12) {
                    words
                    if let title = message.actionTitle { button(title, fills: false) }
                }
                .padding(.leading, 16)
                .padding(.trailing, 10)
                .padding(.vertical, 10)
                .frame(minHeight: 56)
            }
        }
        .background(OL.tray)
        .overlay(alignment: .bottomLeading) {
            if !style.reduceMotion {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(OL.accent)
                        .frame(width: proxy.size.width * remaining, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .accessibilityHidden(true)
            }
        }
        .clipShape(shape)
        // A hairline to hold its edge: the tray's own appearance's line.
        .overlay { shape.strokeBorder(OL.line, lineWidth: 1) }
        .background { shape.fill(OL.tray).olShadow(.float) }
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
            guard !message.stays, !style.reduceMotion else { return }
            let left = max(0, message.seconds - Date.now.timeIntervalSince(message.shownAt))
            withAnimation(.linear(duration: left)) { drained = true }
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Undo, or the message's action: beside the words, or the tray's
    /// width under them.
    private func button(_ title: String, fills: Bool) -> some View {
        Button(action: action) {
            Text(title)
                .font(OLFont.buttonSmall)
                .foregroundStyle(OL.onTray)
                .padding(.horizontal, 14)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 44 : 36)
                .background(OL.onTray.opacity(0.12), in: .capsule)
                .contentShape(.hoverEffect, .capsule)
                // A 44 pt target around the 36 pt capsule.
                .padding(.vertical, fills ? 0 : 4)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(.vertical, fills ? 0 : -4)
        .accessibilityIdentifier("tray.action")
    }

    private var remaining: CGFloat {
        guard !message.stays else { return 1 }
        guard !drained else { return 0 }
        let elapsed = Date.now.timeIntervalSince(message.shownAt)
        return CGFloat(max(0, 1 - elapsed / max(0.1, message.seconds)))
    }
}
