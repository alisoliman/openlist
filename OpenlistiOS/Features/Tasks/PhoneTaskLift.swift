//
//  PhoneTaskLift.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// Where a row is on screen, kept without redrawing the row as it scrolls.
@MainActor
private final class RowFrame {
    var frame: CGRect = .zero
}

/// Holding a row lifts it (`PhoneLongPress`): a light tap, and the row's
/// copy rises over the page, which dims and blurs, with its menu springing
/// out under it (`PhoneLiftOverlay`).
struct PhoneTaskLift: ViewModifier {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.olSelectionScope) private var selectionScope
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var padKeys
    @Environment(\.olCalendarPinching) private var pinching
    @State private var box = RowFrame()

    func body(content: Content) -> some View {
        // On the iPad's sidebar layout a held row drags, with the system
        // menu (`PadTaskRow`); the lift is the phone's.
        // Nor behind a sheet, a cover, the date sheet, Voice, the lift's list
        // picker or Search (`canLift`), under which the lift, drawn over the
        // window, couldn't be seen or put down.
        let navigator = env.navigator
        // Two fingers can spread very slowly on the same row. Cancel
        // the pending long press as soon as the calendar starts zooming.
        let enabled = !pinching && !task.isCompleted && !env.actions.isClosing(task.id) && !env.selection.isSelecting(in: selectionScope)
            && !PadTaskRow.applies(keys: padKeys, padPages: padPages) && navigator.canLift
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { box.frame = $0 }
            // Beside the row's own buttons, which a lift's finger lifting
            // then doesn't press (they wait for `lift` to clear).
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45, maximumDistance: 10).onEnded { _ in
                // Read again as it ends: something may have come up meanwhile.
                guard enabled, env.navigator.canLift, env.navigator.lift == nil else { return }
                env.haptics.play(.impact)
                present()
            }, isEnabled: enabled)
            .accessibilityActions {
                if enabled {
                    Button("Show quick actions") {
                        guard env.navigator.canLift, env.navigator.lift == nil else { return }
                        present()
                    }
                }
            }
    }

    private func present() {
        withAnimation(style.fading(OLStyle.snappy)) {
            env.navigator.lift = PhoneLift(taskID: task.id, frame: box.frame)
        }
    }
}

/// The held row on iPhone and the iPad's system menu share these actions.
/// Only the lift needs the day tiles. On iPad Change date opens the sheet.
@MainActor
struct PhoneTaskQuickActions {
    let task: Block
    let env: PhoneEnvironment

    /// A day, as a tile: its name over its day ("Today" over "Sat 5"), the
    /// task's own on.
    struct Day: Identifiable {
        enum Kind: Hashable { case today, tonight, tomorrow, more }
        let kind: Kind
        /// On the lift's tile: "Today", "Tonight", "Tmrw", "More".
        let name: String
        /// Under it: "Sat 5", "18:00+", "Sun 6", "…".
        let sub: String
        /// In words, for a menu and VoiceOver: "Today", "Tonight",
        /// "Tomorrow", "More dates".
        let label: String
        /// The task is on this day already.
        let isOn: Bool
        var id: Kind { kind }
    }

    /// Today, Tonight, Tomorrow and More, in the menu's order.
    var days: [Day] {
        let now = env.now
        let calendar = env.settings.calendar
        let when = task.when
        let offset = when.dayOffset(now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let short = { (day: Date) in TaskWhen.shortDay(day, offset: 2, now: now, calendar: calendar) }
        return [
            Day(kind: .today, name: "Today", sub: short(today), label: "Today",
                isOn: offset == 0 && !when.isEvening),
            Day(kind: .tonight, name: "Tonight", sub: "\(Tonight.hour):00+", label: "Tonight",
                isOn: offset == 0 && when.isEvening),
            Day(kind: .tomorrow, name: "Tmrw", sub: short(tomorrow), label: "Tomorrow",
                isOn: offset == 1 && !when.isEvening),
            Day(kind: .more, name: "More", sub: "…", label: "More dates", isOn: false),
        ]
    }

    /// Plans the task for `day`, keeping a time it has for Today and
    /// Tomorrow; More opens the date sheet on it.
    func choose(_ day: Day.Kind) {
        let now = env.now
        let calendar = env.settings.calendar
        switch day {
        case .today: env.actions.setWhen([task], to: .today(now: now, calendar: calendar), keepsTime: true)
        case .tonight: env.actions.setWhen([task], to: .tonight(now: now, calendar: calendar), keepsTime: false)
        case .tomorrow: env.actions.setWhen([task], to: .tomorrow(now: now, calendar: calendar), keepsTime: true)
        case .more: env.navigator.openDateSheet([task.id])
        }
    }

    /// Move to list…: the list picker, over the page.
    func moveToList() { env.navigator.liftMovesTaskID = task.id }

    var flagTitle: String { task.isFlagged ? "Unflag" : "Flag" }
    var flagSymbol: String { task.isFlagged ? "flag.slash" : "flag" }
    func toggleFlag() { env.actions.setFlagged(!task.isFlagged, for: [task]) }

    /// Start focus: works on it, Focus opening once it has started.
    func startFocus() {
        if env.actions.startWork(task) { env.navigator.open(.working) }
    }

    /// Copy link needs the library's ID for the link.
    var canCopyLink: Bool { env.libraryID != nil }

    func copyLink() {
        guard let libraryID = env.libraryID else { return }
        UIPasteboard.general.url = LocalLink(libraryID: libraryID, target: .task(task.id)).url()
        env.tray.show("Copied a link to “\(task.displayTitle)”", icon: "link", tone: .neutral, seconds: 3)
    }

    /// Move to Trash, with Undo; whether it went.
    @discardableResult
    func trash() -> Bool { env.actions.trash([task]) }
}

extension View {
    func phoneTaskLift(_ task: Block) -> some View { modifier(PhoneTaskLift(task: task)) }
}

/// The lifted row and its menu (`PhoneLongPress`) over the dimmed, blurred
/// page: the row's copy on a white card, a little larger, with its shadow,
/// where the row was; under it (over it, near the screen's foot) the menu:
/// Today, Tonight, Tomorrow and More as tiles, then Move to list…, Flag,
/// Start focus, Copy link and Move to Trash in red. A tap outside puts it
/// down.
struct PhoneLiftOverlay: View {
    let lift: PhoneLift
    let size: CGSize
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var shown = false
    @State private var menuHeight: CGFloat?
    /// Putting the row down: a second tap meanwhile does nothing.
    @State private var closing = false
    /// Trash's warning.
    @State private var trashed = 0

    static let menuWidth: CGFloat = 290

    var body: some View {
        let task = env.store.block(id: lift.taskID)
        let large = dynamicTypeSize.isAccessibilitySize
        let rowHeight = max(58, lift.frame.height)
        let rowTop = lift.frame.midY - rowHeight / 2
        // Under the row when it fits, else over it; at the largest text
        // sizes, where neither may, on the roomier side, scrolling.
        let roomBelow = size.height - 24 - (rowTop + rowHeight + 10)
        let roomAbove = rowTop - 10 - 54
        let height = menuHeight ?? 360
        let below = height < roomBelow || (height >= roomAbove && roomBelow >= roomAbove)
        let shownHeight = min(height, max(160, below ? roomBelow : roomAbove))
        let menuTop = below ? rowTop + rowHeight + 10 : max(54, rowTop - 10 - shownHeight)
        ZStack(alignment: .topLeading) {
            // The page, dimmed: a tap there puts the row down.
            Color.clear
                .contentShape(.rect)
                .onTapGesture { close() }
                .accessibilityHidden(true)
            if let task {
                row(task)
                    .frame(width: size.width - 32, alignment: .leading)
                    .frame(minHeight: rowHeight)
                    // Scale around the row itself, independent of how far
                    // down the screen the finger was.
                    .scaleEffect(shown && !style.reduceMotion ? 1.02 : 1, anchor: .center)
                    .offset(x: 16, y: rowTop)
                    // Put down, it settles and fades into the row under it.
                    .opacity(shown ? 1 : 0)
                ScrollView {
                    menu(task)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { menuHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(height <= shownHeight)
                .frame(width: large ? size.width - 32 : min(Self.menuWidth, size.width - 32), height: shownHeight)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: OL.Pair.ink.color.opacity(0.2), radius: 25, y: 20)
                .scaleEffect(shown || style.reduceMotion ? 1 : 0.96, anchor: below ? .top : .bottom)
                .opacity(shown ? 1 : 0)
                .offset(x: 16, y: menuTop)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(!closing)
        .olHaptic(.warning, trigger: trashed)
        // Measure before revealing the menu. A taller text size can put
        // it on the other side of the row.
        .onChange(of: menuHeight != nil) { _, measured in
            guard measured, !closing else { return }
            withAnimation(style.fading(OLStyle.snappy)) { shown = true }
        }
        .onChange(of: task == nil, initial: true) { _, gone in
            if gone, env.navigator.lift?.id == lift.id { env.navigator.lift = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .accessibilityIdentifier("lift")
    }

    /// The row's copy: its ring and title, 16 pt medium, on the white card.
    private func row(_ task: Block) -> some View {
        HStack(spacing: 14) {
            OLCheckmark(state: .open, size: 24)
            Text(task.displayTitle)
                .font(.callout.weight(.medium))
                .foregroundStyle(OL.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 58)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.ink.color.opacity(shown ? 0.2 : 0), radius: 20, y: 20)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lift.row")
    }

    private func menu(_ task: Block) -> some View {
        let actions = PhoneTaskQuickActions(task: task, env: env)
        let tiles = actions.days.map { day in
            tile(day.name, day.sub, label: day.label, on: day.isOn) {
                if day.kind == .more {
                    close { actions.choose(.more) }
                } else {
                    env.haptics.play(.selection)
                    close { actions.choose(day.kind) }
                }
            }
        }
        return VStack(spacing: 0) {
            Group {
                // Four across, or two by two at the largest text sizes.
                if dynamicTypeSize.isAccessibilitySize {
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        GridRow { tiles[0]; tiles[1] }
                        GridRow { tiles[2]; tiles[3] }
                    }
                } else {
                    HStack(spacing: 6) { ForEach(tiles.indices, id: \.self) { tiles[$0] } }
                }
            }
            .padding(12)
            item("Move to list…", symbol: "folder") {
                close { actions.moveToList() }
            }
            item(actions.flagTitle, symbol: actions.flagSymbol) {
                actions.toggleFlag()
                close()
            }
            item("Start focus", symbol: "forward.end") {
                close { actions.startFocus() }
            }
            if actions.canCopyLink {
                item("Copy link", symbol: "link") {
                    actions.copyLink()
                    close()
                }
            }
            item("Move to Trash", symbol: "trash", tint: OL.danger) {
                trashed += 1
                actions.trash()
                close()
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(OL.card.opacity(0.96))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quick actions")
    }

    /// A day tile: its name over its day, the task's own in ink.
    private func tile(_ name: String, _ sub: String, label: String? = nil, on: Bool,
                      action: @escaping () -> Void) -> AnyView {
        AnyView(Button { if !closing { action() } } label: {
            VStack(spacing: 0) {
                Text(name).font(.footnote.weight(.semibold))
                Text(sub).font(.system(size: 10, weight: .medium)).opacity(0.7)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(on ? OL.onAccent : OL.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(on ? OL.accent : OL.sunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(sub == "…" ? label ?? name : "\(label ?? name), \(sub)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("lift.\(name.lowercased())"))
    }

    /// A row of the menu: its words, its glyph at the end, a hairline above.
    private func item(_ title: String, symbol: String, tint: Color = OL.ink, action: @escaping () -> Void) -> some View {
        Button { if !closing { action() } } label: {
            HStack(spacing: 12) {
                Text(title).font(.callout)
                Spacer(minLength: 8)
                Image(systemName: symbol).font(.system(size: 17, weight: .regular))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .overlay(alignment: .top) { Rectangle().fill(OL.rowLine).frame(height: 1) }
        .accessibilityIdentifier("lift.\(title)")
    }

    /// Clear the menu, row and scrim together before acting on the list.
    /// An interrupted entrance can finish much sooner than a fixed delay.
    private func close(then: (@MainActor () -> Void)? = nil) {
        guard !closing, env.navigator.lift?.id == lift.id else { return }
        closing = true
        let navigator = env.navigator
        let liftID = lift.id
        withAnimation(style.fading(OLStyle.dismiss), completionCriteria: .logicallyComplete) {
            shown = false
            navigator.lift?.isLeaving = true
        } completion: {
            navigator.finishLift(liftID, then: then)
        }
    }
}

extension PhoneNavigator {
    /// A link or another lift can take the menu's place during dismissal.
    /// Only the one that actually left may carry out its action, once.
    func finishLift(_ id: UUID, then action: (@MainActor () -> Void)?) {
        guard let lift, lift.id == id, lift.isLeaving else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { self.lift = nil }
        action?()
    }
}
