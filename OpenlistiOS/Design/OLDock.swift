//
//  OLDock.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C20 Dock

/// The floating dock: Today, Inbox, Lists and Work in a 64 pt capsule, and the
/// accent + beside it (`.dock`, `.tabbar`, `.fab`), in Liquid Glass. Each tab
/// shows its symbol over a one-word label, filled while it's on show. One
/// accent, whichever tab: the tab on show in the accent's words
/// (`OL.accentText`) on the shell's one selection wash (`OL.selectionWash`),
/// the rest in the secondary ink, as a system tab bar keeps one tint, and
/// the Inbox's count in the accent with white digits, as the iPad's and the
/// Mac's sidebars draw it (HIG Tab bars › Best practices: "Include tab
/// labels to help with navigation", "Prefer filled symbols"). VoiceOver
/// reads each as a tab ("Inbox, 6 to triage") and the + as "New task", or
/// "New task in Weekend in Kyoto" on that list's page.
struct OLDock: View {
    @Binding var tab: PhoneTab
    var inboxCount: Int
    var captureLabel = "New task"
    /// Tapping the tab on show: back to its root.
    var reselect: (PhoneTab) -> Void = { _ in }
    var captureByVoice: (() -> Void)?
    let capture: () -> Void
    @Namespace private var namespace
    @Environment(\.olStyle) private var style
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @State private var capturePressed = false
    /// Taps on each tab, which bounce its symbol.
    @State private var taps: [PhoneTab: Int] = [:]

    var body: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                tabBar
                captureButton
            }
        }
        .padding(.horizontal, OLMetrics.gutter)
        .olFeedback(.selection, trigger: tab)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PhoneTab.allCases) { item in
                tabButton(item)
            }
        }
        .padding(6)
        .frame(height: OLMetrics.dockHeight)
        // Regular glass tinted toward the surface, so rows scrolling beneath
        // stay a soft shade behind the labels; no fill painted under it, which
        // would replace the material (Layout › Visual hierarchy). Reduce
        // Transparency gets the opaque surface instead.
        .background {
            if reducesTransparency { Capsule(style: .continuous).fill(OL.surface) }
        }
        .glassEffect(.regular.tint(OL.surface.opacity(reducesTransparency ? 1 : 0.86)), in: .capsule)
        .olGlassShadow(.float, in: Capsule(), fill: OL.surface)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityLabel("Tabs")
    }

    private func tabButton(_ item: PhoneTab) -> some View {
        let isOn = tab == item
        let showsBadge = item == .inbox && inboxCount > 0
        return Button {
            taps[item, default: 0] += 1
            if isOn { reselect(item) } else {
                withAnimation(style.animation(.snappy(duration: 0.28))) { tab = item }
            }
        } label: {
            // The symbol over its one-word label, as a system tab bar draws a
            // compact tab: 17 pt symbols, filled on the tab on show, and the
            // words at caption 2, 11 pt at the default size. The words grow
            // with the text size up to AX1 (20 pt), the largest at which the
            // four still fit the 64 pt bar on the narrowest iPhone; past it
            // the Large Content Viewer below shows each tab large.
            VStack(spacing: 2) {
                Image(systemName: item.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .symbolVariant(isOn ? .fill : .none)
                    .symbolEffect(.bounce.down, value: taps[item, default: 0])
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if showsBadge { badge }
                    }
                Text(item.title)
                    .font(Self.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .dynamicTypeSize(...Self.largestLabel)
            }
            .foregroundStyle(isOn ? OL.accentText : OL.muted)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                if isOn {
                    Capsule(style: .continuous)
                        .fill(OL.selectionWash)
                        .matchedGeometryEffect(id: "tab", in: namespace)
                }
            }
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .accessibilityElement(children: .ignore)
        // The design's labels: the count on the other tabs' dock, where the
        // Inbox's own screen doesn't say it.
        .accessibilityLabel(showsBadge && !isOn ? "Inbox, \(inboxCount) to triage" : item.title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("dock.\(item.rawValue)")
        // The dock keeps its size at every text size, its words to AX1; a
        // long press shows the tab large, as the system tab bar does.
        .accessibilityShowsLargeContentViewer {
            Label(showsBadge ? "Inbox, \(inboxCount)" : item.title, systemImage: item.symbol)
        }
    }

    /// A tab's word: semibold caption 2, which scales with the text size.
    private static let label = Font.caption2.weight(.semibold)
    /// The largest text size the tabs' words take (`label` at 20 pt): the
    /// symbol, the 2 pt gap and the word's line fill the 52 pt tab, and
    /// "Today" fits a quarter of the bar beside the + on a 375 pt iPhone.
    static let largestLabel = DynamicTypeSize.accessibility1

    /// `.badge`: beside the symbol's top right, its left edge 2 pt past the
    /// symbol's right and its middle by the symbol's top, so it never
    /// covers the symbol at any text size (the symbol keeps its 17 pt, the
    /// count stops at extra large) and grows rightward into the tab's room.
    /// In the accent with white digits (4.9:1 in light, 7:1 in dark and with
    /// Increase Contrast), the app's one accent, as the + beside it.
    private var badge: some View {
        Text(inboxCount > 99 ? "99+" : "\(inboxCount)")
            .font(OLFont.badge)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(OL.onAccent)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(OL.accent, in: .capsule)
            .fixedSize()
            .contentTransition(.numericText())
            // Hung from a point at the symbol's top right: a frame with no
            // size there, the count running out of it to the right.
            .frame(width: 0, height: 0, alignment: .leading)
            .offset(x: 2, y: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var captureButton: some View {
        ZStack {
            // The design's 26 pt plus at a 2.2 stroke draws 16 pt across.
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(OL.onAccent)
                .frame(width: OLMetrics.dockHeight, height: OLMetrics.dockHeight)
                .contentShape(.circle)
                .accessibilityHidden(true)
            OLCaptureButton(label: captureLabel, isPressed: $capturePressed, sayTasks: captureByVoice, typeTask: capture)
        }
        .frame(width: OLMetrics.dockHeight, height: OLMetrics.dockHeight)
        .glassEffect(.regular.tint(OL.accent).interactive(), in: .circle)
        .olGlassShadow(.fab, in: Circle(), fill: OL.accent)
        .scaleEffect(capturePressed && !style.reduceMotion ? 0.96 : 1)
        .opacity(capturePressed ? 0.9 : 1)
        .animation(style.animation(.easeOut(duration: 0.12)), value: capturePressed)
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
    /// The design's sheet: the mode's card (`surface`, or `card` over a
    /// dashboard), 28 pt corners, and the grabber when it can be dragged to
    /// another height. A sheet of one height goes
    /// without: a grabber says it resizes (Sheets › iOS, iPadOS: "Include a
    /// grabber in a resizable sheet").
    func olSheet(grabber: Bool = true, mode: OLSurfaceMode = .utility) -> some View {
        presentationBackground(mode.card)
            .presentationCornerRadius(28)
            .presentationDragIndicator(grabber ? .visible : .hidden)
    }
}

// MARK: - C24 Tray

/// The tray (`.tray`): a card in the other appearance's colours, so it
/// stands off whatever page it's over: the warm dark with white words over
/// a light page, the paper with ink over a dark one, where a dark tray
/// would sink among the cards. A hairline holds its edge (stronger with
/// Increase Contrast), 16 pt corners, its Undo, and a 2 pt bar in the honey
/// draining over the message's time, whatever happened: a failure says so
/// in words and a glyph, not in the bar's colour. At the accessibility
/// sizes the task it names keeps to one line and Undo takes a line of its
/// own, so the tray stays a few lines high.
struct OLTrayView: View {
    let message: TrayMessage
    let action: () -> Void
    var dismiss: () -> Void = {}
    /// Whether VoiceOver hears it: only the tray in front of everything speaks.
    var announces = true
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var drained = false
    /// How far it's being swiped down, which it follows; let go short of
    /// dismissing, it settles back.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.25))) private var pull: CGFloat = 0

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
        .background(Self.surface)
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Rectangle()
                    .fill(OL.accentText)
                    .frame(width: proxy.size.width * remaining, height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(shape)
        // A hairline to hold its edge: the tray's own appearance's line.
        .overlay { shape.strokeBorder(OL.line, lineWidth: 1) }
        // Every colour inside, the tokens included, from the other appearance.
        .environment(\.colorScheme, colorScheme == .dark ? .light : .dark)
        // The shadow the page's appearance casts.
        .background { shape.fill(Self.surface).olShadow(.float) }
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
            guard !message.stays else { return }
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
                    .foregroundStyle(OL.danger)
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
        .foregroundStyle(OL.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Undo, or the message's action: beside the words, or the tray's
    /// width under them.
    private func button(_ title: String, fills: Bool) -> some View {
        Button(action: action) {
            Text(title)
                .font(OLFont.buttonSmall)
                .foregroundStyle(OL.ink)
                .padding(.horizontal, 14)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 44 : 36)
                .background(OL.ink.opacity(0.12), in: .capsule)
                .contentShape(.hoverEffect, .capsule)
                // A 44 pt target around the 36 pt capsule.
                .padding(.vertical, fills ? 0 : 4)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(.vertical, fills ? 0 : -4)
        .accessibilityIdentifier("tray.action")
    }

    /// The tray's card, drawn in the other appearance: its dark (the light
    /// page's) is the warm dark of a dark mode's utility card, darker with
    /// Increase Contrast, the floating bar's; its light (the dark page's) the
    /// paper. Ink reads on each at 12:1 or more.
    private static let surface = OLColorPair(light: 0xF5F5F7, dark: 0x2C2C2E,
                                             increasedLight: 0xFFFFFF, increasedDark: 0x1C1C1E).color

    private var remaining: CGFloat {
        guard !message.stays else { return 1 }
        guard !drained else { return 0 }
        let elapsed = Date.now.timeIntervalSince(message.shownAt)
        return CGFloat(max(0, 1 - elapsed / max(0.1, message.seconds)))
    }
}
