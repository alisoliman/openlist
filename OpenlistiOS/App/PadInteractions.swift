import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// The iPad's pointer, drag and drop and keys on a page's task rows
// (`Pad`): rows drag onto the sidebar's lists to move there, onto
// Today to plan them for today, and onto a day of Calendar to date them, a
// page's selection travelling together; the arrow keys move a well from
// row to row, which E completes, F flags, Return opens and ⌫ moves to Trash.

// MARK: - Dragging rows

/// Rows in hand: their tasks' IDs, inside this app alone.
enum PadTaskDrag {
    static let type = UTType(exportedAs: "app.openlist.task-drag")

    static func provider(for ids: [UUID]) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(ids.map(\.uuidString).joined(separator: ",").utf8)
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { load in
            load(data, nil)
            return nil
        }
        return provider
    }

    /// The IDs the drop's items carry, in order.
    static func load(_ providers: [NSItemProvider]) async -> [UUID] {
        var ids: [UUID] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            let data: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            ids += text.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
        }
        return ids
    }
}

/// Where the sidebar takes dropped rows.
enum PadDropTarget: Hashable {
    /// Today: planned for today.
    case today
    /// Calendar: its page opens under the drag (spring-loaded), for a day.
    case calendar
    /// A list (the Inbox too): moved there.
    case list(UUID)
    /// One of Calendar's days: dated that day.
    case day(Date)
}

/// What dropping rows on a place changes: the tasks it moves or dates,
/// and none when they're there already, so a drop that changes nothing
/// plays no haptic and offers no Undo.
enum PadDrop {
    /// The tasks among `tasks` that dropping them on `target` would change.
    static func changing(_ tasks: [Block], to target: PadDropTarget, today: Date, calendar: Calendar) -> [Block] {
        let tasks = tasks.filter { $0.isTask && $0.trashID == nil && !$0.isDeleted }
        switch target {
        case .calendar: return []
        case let .list(id): return tasks.filter { $0.listID != id }
        case .today: return dated(tasks, on: today, calendar: calendar)
        case let .day(day): return dated(tasks, on: day, calendar: calendar)
        }
    }

    /// Open tasks not planned for `day` already.
    private static func dated(_ tasks: [Block], on day: Date, calendar: Calendar) -> [Block] {
        tasks.filter { task in
            !task.isCompleted && (task.isSomeday || task.dueDate.map { !calendar.isDate($0, inSameDayAs: day) } ?? true)
        }
    }

    /// Drops `ids` on `target`: moves or dates the tasks it changes, as one
    /// step with Undo. Whether anything changed.
    @discardableResult
    static func drop(_ ids: [UUID], on target: PadDropTarget, env: PhoneEnvironment) -> Bool {
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: env.now)
        let changing = changing(ids.compactMap { env.store.block(id: $0) }, to: target, today: today, calendar: calendar)
        guard !changing.isEmpty else { return false }
        switch target {
        case .today:
            env.actions.schedule(changing, on: today)
        case let .day(day):
            env.actions.schedule(changing, on: calendar.startOfDay(for: day))
        case let .list(id):
            guard let list = env.store.list(id: id) else { return false }
            return env.actions.move(changing, to: list)
        case .calendar:
            return false
        }
        return true
    }
}

/// A place that takes rows dropped on it (`PadDropTarget`), ringed in the
/// ink while they're over it. Calendar's row opens its page as rows rest on
/// it, as a spring-loaded folder does, so they land on a day there; it's
/// ringed while they wait, and takes no drop itself.
struct PadRowDrop: ViewModifier {
    let target: PadDropTarget?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var targeted = false

    func body(content: Content) -> some View {
        if let target {
            content
                // Only Calendar opens under a drag: its days take the rows.
                .springLoadingBehavior(target == .calendar ? .enabled : .disabled)
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(OL.ink.opacity(0.7), lineWidth: 2)
                            .background(OL.Tint.well.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(target.isDay ? -6 : 0)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .animation(style.fading(OLStyle.snappy), value: targeted)
                .onDrop(of: [PadTaskDrag.type], isTargeted: $targeted) { providers in
                    guard target != .calendar else { return false }
                    let env = env
                    Task { @MainActor in
                        let ids = await PadTaskDrag.load(providers)
                        guard PadDrop.drop(ids, on: target, env: env) else { return }
                        env.haptics.play(.soft)
                        // A page's selection dropped whole is done with, as
                        // the select bar's actions end it.
                        if env.selection.isActive, Set(ids) == Set(env.selection.ids) { env.selection.end() }
                    }
                    return true
                }
                .olHaptic(.selection, trigger: targeted) { _, new in new }
        } else {
            content
        }
    }
}

private extension PadDropTarget {
    var isDay: Bool { if case .day = self { true } else { false } }
}

// MARK: - A row on the iPad's page

extension View {
    /// A task row on a page of the iPad's main column: it drags, sits on the
    /// keys' well while the arrow keys are on it, and reports where it is
    /// for them.
    func padTaskRow(_ task: Block) -> some View {
        modifier(PadTaskRow(task: task))
    }

    /// The order of a page's rows, from its data (`PadKeys`), for a page
    /// whose rows are lazy: the keys reach rows not drawn yet, scrolling to
    /// each by its `scrollID`.
    func padRowOrder(_ rows: [PadRowEntry]) -> some View {
        modifier(PadRowOrder(rows: rows))
    }
}

struct PadTaskRow: ViewModifier {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var keys
    @Environment(\.olStyle) private var style
    @Environment(\.olSelectionScope) private var selectionScope

    /// Whether `PadTaskRow` takes a row on this page: the iPad's sidebar
    /// layout, where a held row drags and the system menu stands in for the
    /// phone's lift (`PhoneTaskLift` stands back).
    static func applies(keys: PadKeys?, padPages: Set<String>) -> Bool {
        keys != nil && !padPages.isEmpty
    }

    /// What holding the row drags: the row alone; while its page selects
    /// and it's open, the selection, the row picked into it. A done or
    /// dwelling row, which can't be picked, drags only itself.
    static func dragged(_ task: Block, selection: PhoneSelection, scope: String?, isClosing: Bool) -> [UUID] {
        guard selection.isSelecting(in: scope), !task.isCompleted, !isClosing else { return [task.id] }
        selection.pick(task.id)
        return selection.ids
    }

    func body(content: Content) -> some View {
        if let keys, Self.applies(keys: keys, padPages: padPages) {
            let selection = env.selection
            let selecting = selection.isSelecting(in: selectionScope)
            let focused = keys.taskID == task.id && !selecting && !keys.isEditingText
            let isClosing = env.actions.isClosing(task.id)
            // In hand while the page selects: every row picked, this one too.
            let count = selecting && !task.isCompleted && !isClosing
                ? selection.count + (selection.contains(task.id) ? 0 : 1) : 1
            content
                // No menu while the page selects: a held row there is a pick.
                .contextMenu { if !selecting { PhoneTaskMenu(task: task) } }
                // Keep keyboard focus visible even on an opaque selection.
                .overlay {
                    if focused {
                        OLTaskRowMetrics.highlightShape
                            .strokeBorder(OL.lineStrong, lineWidth: 1.5)
                            .padding(OLTaskRowMetrics.highlightInsets)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                            .accessibilityHidden(true)
                    }
                }
                .animation(style.fading(OLStyle.snappy), value: focused)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { keys.report(task.id, frame: $0) }
                .onDisappear { keys.report(task.id, frame: nil) }
                // While the page selects, the selection travels together,
                // as the sidebar's places take it (`PadRowDrop`).
                .onDrag {
                    PadTaskDrag.provider(for: Self.dragged(task, selection: selection, scope: selectionScope,
                                                           isClosing: env.actions.isClosing(task.id)))
                } preview: {
                    PadDragPreview(title: task.displayTitle, count: max(1, count))
                }
                // The keys scroll to it by its task.
                .id(task.id)
        } else {
            content
        }
    }
}

/// A lazy page's rows in order, said to the keys while the page is on show:
/// a page under another (pushed over it, or a tab away) says nothing until
/// it's back.
private struct PadRowOrder: ViewModifier {
    let rows: [PadRowEntry]
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var keys
    @State private var page = UUID()
    @State private var isOnShow = false

    func body(content: Content) -> some View {
        if let keys, !padPages.isEmpty {
            content
                .onAppear {
                    isOnShow = true
                    keys.setOrder(rows, for: page)
                }
                .onChange(of: rows) { if isOnShow { keys.updateOrder(rows, for: page) } }
                .onDisappear {
                    isOnShow = false
                    keys.setOrder(nil, for: page)
                }
        } else {
            content
        }
    }
}

/// What a dragged row looks like in hand: its title on a white pill, and
/// for several the count beside it.
private struct PadDragPreview: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            Circle().strokeBorder(OL.lineStrong, lineWidth: 1.5).frame(width: 20, height: 20)
            Text(title).font(.body).foregroundStyle(OL.ink).lineLimit(1)
            if count > 1 {
                Text("\(count)")
                    .font(.footnote.weight(.bold).monospacedDigit())
                    .foregroundStyle(OL.onAccent)
                    .padding(.horizontal, 7)
                    .frame(minHeight: 22)
                    .background(OL.accent, in: .capsule)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .frame(maxWidth: 360)
        .background(OL.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Keys

/// A row of a lazy page in its order: its task, and the ID its page scrolls
/// to it by.
struct PadRowEntry: Hashable {
    let task: UUID
    let scrollID: AnyHashable

    init(task: UUID, scrollID: some Hashable) {
        self.task = task
        self.scrollID = AnyHashable(scrollID)
    }
}

/// Where the hardware keyboard is on the page on show (`Pad`): the row the
/// arrow keys put their well on, which E completes, F flags, Return opens and ⌫
/// moves to Trash. The keys go top to bottom through the page's rows: as a
/// lazy page orders them from its data (`padRowOrder`), else as the rows
/// drawn report where they are (`padTaskRow`). When the row they're on goes
/// (done, moved, trashed), they stay in place, on the row that takes it.
@Observable
@MainActor
final class PadKeys {
    /// The row the keys are on.
    var taskID: UUID?
    /// No date supplies the action for its current card while it's on screen.
    /// The card owns its transition, review progress and Undo.
    var trashUndatedCard: (() -> Void)?
    /// Bumped to bring `taskID`'s row into view (`OLScreen`), by `revealID`.
    private(set) var reveals = 0
    private(set) var revealID: AnyHashable?
    /// A text field or view has the keyboard: the keys are its.
    private(set) var isEditingText = false
    @ObservationIgnored private var editing: Set<ObjectIdentifier> = []
    @ObservationIgnored private var frames: [UUID: CGRect] = [:]
    /// Lazy pages' orders, the page on top last.
    @ObservationIgnored private var orders: [(page: UUID, rows: [PadRowEntry])] = []

    private var order: [PadRowEntry]? { orders.last?.rows }

    /// A row drawn at `frame`, or gone (nil).
    func report(_ id: UUID, frame: CGRect?) {
        let old = frames[id]
        frames[id] = frame
        // A lazy page's row scrolled away is still there.
        guard frame == nil, taskID == id, let old, order?.contains(where: { $0.task == id }) != true else { return }
        let rows = drawnRows
        taskID = rows.first { (frames[$0]?.minY ?? 0) >= old.minY - 1 } ?? rows.last
    }

    /// A lazy page's rows as it comes on show (on top of the others), or nil
    /// as it goes. The keys' row, gone from it, gives way to the one in its
    /// place.
    func setOrder(_ rows: [PadRowEntry]?, for page: UUID) {
        let before = order
        orders.removeAll { $0.page == page }
        if let rows { orders.append((page, rows)) }
        keepRow(from: before)
    }

    /// A lazy page's rows changed while it's on show: in place, so a page
    /// under it can't come out on top.
    func updateOrder(_ rows: [PadRowEntry], for page: UUID) {
        guard let index = orders.firstIndex(where: { $0.page == page }) else { return }
        let before = order
        orders[index].rows = rows
        keepRow(from: before)
    }

    /// The keys' row, gone from the order, gives way to the one in its place.
    private func keepRow(from before: [PadRowEntry]?) {
        let rows = order
        guard let taskID, let before, let rows, !rows.contains(where: { $0.task == taskID }),
              let index = before.firstIndex(where: { $0.task == taskID }) else { return }
        let remaining = before.filter { entry in rows.contains { $0.task == entry.task } || entry.task == taskID }
        let at = remaining.firstIndex { $0.task == taskID } ?? index
        let next = remaining.dropFirst(at + 1).first ?? remaining.prefix(at).last
        self.taskID = next?.task
    }

    /// The rows on show, top to bottom.
    var rows: [UUID] { order?.map(\.task) ?? drawnRows }

    private var drawnRows: [UUID] {
        frames.filter { $0.value.width > 0 && $0.value.height > 0 }
            .sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
            .map(\.key)
    }

    /// Moves the well a row down (1) or up (−1); from nowhere, to the first
    /// or the last row.
    func move(_ step: Int) {
        let rows = rows
        guard !rows.isEmpty else { return }
        if let taskID, let index = rows.firstIndex(of: taskID) {
            self.taskID = rows[min(rows.count - 1, max(0, index + step))]
        } else {
            taskID = step > 0 ? rows[0] : rows[rows.count - 1]
        }
        revealID = taskID.map { id in order?.first { $0.task == id }?.scrollID ?? AnyHashable(id) }
        reveals += 1
    }

    /// The keys' row, while it's on the page.
    var focusedRow: UUID? {
        guard let taskID, frames[taskID] != nil || order?.contains(where: { $0.task == taskID }) == true else { return nil }
        return taskID
    }

    func clear() {
        if taskID != nil { taskID = nil }
    }

    /// A field began or ended taking the keyboard: the keys are the page's
    /// only while none has it.
    func editing(_ field: AnyObject, began: Bool) {
        if began { editing.insert(ObjectIdentifier(field)) } else { editing.remove(ObjectIdentifier(field)) }
        if isEditingText != !editing.isEmpty { isEditingText = !editing.isEmpty }
    }
}

extension EnvironmentValues {
    /// The iPad workspace's keys, for its rows and pages.
    @Entry var padKeys: PadKeys?
}

extension FocusedValues {
    /// The iPad workspace's row keys, for the menu bar (`PhoneCommands`).
    @Entry var padTaskKeys: PadTaskKeys?
}

/// What the menu bar's Task menu does on the page on show.
struct PadTaskKeys {
    /// Off while a sheet, cover or Select's bar is up or a field has the
    /// keyboard.
    let isAvailable: Bool
    /// The keys are on a row.
    let hasRow: Bool
    let hasUndatedCard: Bool
    let move: (Int) -> Void
    let newTask: () -> Void
    let complete: () -> Void
    let flag: () -> Void
    let flagTitle: String
    let open: () -> Void
    let trash: () -> Void
    let changeDate: (() -> Void)?
    let clear: () -> Void
}

/// Which of the Task keys the window takes. Its one rule: an unmodified key
/// never pre-empts anything else that could want it. So none while a sheet,
/// cover or Select's bar is up, a view controller is presented anywhere (an
/// alert, a page's own sheet, a popover, the Share sheet), a menu is open,
/// the focus system or Full Keyboard Access has an item, VoiceOver is
/// running or a field is typing; and a row's keys only on a row.
struct PadKeyGate: Equatable {
    enum Key: Hashable, CaseIterable {
        case down, up, newTask, complete, flag, open, changeDate, trash, clear
    }

    /// No navigator sheet, cover or Select's bar (`isAvailable(...)`).
    var isAvailable: Bool
    var isPresenting = false
    var isMenuOpen = false
    var isFocusing = false
    var isVoiceOverRunning = false
    var isTyping = false
    var hasRow = false
    var hasUndatedCard = false
    var canChangeDate = false

    /// Nothing else could want the window's keys.
    var isInCharge: Bool {
        isAvailable && !isPresenting && !isMenuOpen && !isFocusing && !isVoiceOverRunning && !isTyping
    }

    var keys: [Key] {
        guard isInCharge else { return [] }
        if hasUndatedCard { return [.newTask, .trash] }
        var keys: [Key] = [.down, .up, .newTask]
        guard hasRow else { return keys }
        keys += [.complete, .flag, .open, .trash, .clear]
        if canChangeDate { keys.append(.changeDate) }
        return keys
    }

    /// Only the arrows go ahead of the system's own uses of them (a scroll
    /// view's), and only while in charge; Space, Return and Esc come through
    /// the responder chain as any key does.
    static func wantsPriority(_ key: Key) -> Bool { key == .down || key == .up }

    static func isAvailable(sheetUp: Bool, coverUp: Bool, selecting: Bool) -> Bool {
        !sheetUp && !coverUp && !selecting
    }

    /// The gate as `window` stands now.
    @MainActor
    static func live(in window: UIWindow?, isAvailable: Bool, catcher: UIResponder? = nil, hasRow: Bool = false,
                     hasUndatedCard: Bool = false, canChangeDate: Bool = false) -> PadKeyGate {
        PadKeyGate(isAvailable: isAvailable, isPresenting: PadWindowState.isPresenting(in: window),
                   isMenuOpen: PadWindowState.isMenuOpen(in: window), isFocusing: PadWindowState.isFocusing(in: window),
                   isVoiceOverRunning: UIAccessibility.isVoiceOverRunning,
                   isTyping: PadWindowState.isTyping(in: window, except: catcher),
                   hasRow: hasRow, hasUndatedCard: hasUndatedCard, canChangeDate: canChangeDate)
    }
}

/// What has the window, as UIKit tells it.
@MainActor
enum PadWindowState {
    /// The scene's key window, for checks from outside a view.
    /// Only an app window at the normal level counts: an overlay window that
    /// becomes key leaves none, which the checks take as covered.
    static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first { isAppKeyWindow(isKey: $0.isKeyWindow, level: $0.windowLevel) }
    }

    /// A key window at the normal level: the app's own, not an overlay's.
    static func isAppKeyWindow(isKey: Bool, level: UIWindow.Level) -> Bool {
        isKey && level == .normal
    }

    /// A view controller is presented from anywhere in the window, a child
    /// that defines its own presentation context included; or the window
    /// isn't key (a system alert, another window has the keys), or isn't
    /// known, which counts as covered rather than free.
    static func isPresenting(in window: UIWindow?) -> Bool {
        guard let window, window.isKeyWindow else { return true }
        func presents(_ controller: UIViewController) -> Bool {
            controller.presentedViewController != nil || controller.children.contains(where: presents)
        }
        return window.rootViewController.map(presents) ?? false
    }

    /// A context menu or a pull-down menu is open: UIKit draws it in a
    /// container of its own near the top of a window of the scene. A
    /// fallback beside `isPresenting` and `isFocusing`, which see most menus
    /// too; unknown, it counts as open.
    static func isMenuOpen(in window: UIWindow?) -> Bool {
        guard let window else { return true }
        func holdsMenu(_ view: UIView, depth: Int) -> Bool {
            guard !view.isHidden, view.alpha > 0 else { return false }
            if String(describing: type(of: view)).contains("ContextMenu") { return true }
            return depth < 4 && view.subviews.contains { holdsMenu($0, depth: depth + 1) }
        }
        return (window.windowScene?.windows ?? [window]).contains { holdsMenu($0, depth: 0) }
    }

    /// Something the navigator doesn't own covers the window: a page's own
    /// sheet, an alert, a menu.
    static func isCovered(_ window: UIWindow?) -> Bool {
        isPresenting(in: window) || isMenuOpen(in: window)
    }

    /// The focus system (Full Keyboard Access, Tab) has an item focused.
    static func isFocusing(in window: UIWindow?) -> Bool {
        guard let window else { return false }
        return UIFocusSystem.focusSystem(for: window)?.focusedItem != nil
    }

    /// A text input other than `except` is first responder.
    static func isTyping(in window: UIWindow?, except: UIResponder?) -> Bool {
        guard let responder = window?.firstResponderView, responder !== except else { return false }
        return responder is UIKeyInput
    }
}

/// The workspace's keys: the Task menu's commands for the menu bar and the
/// ⌘ overlay, run on the row the well is on, and the well cleared as the
/// page changes. The same keys are caught first by `PadKeyCatcher`, as the
/// page's scroll view would otherwise take the arrows and Space for itself.
struct PadKeysHost: ViewModifier {
    let keys: PadKeys
    @Environment(PhoneEnvironment.self) private var env

    func body(content: Content) -> some View {
        let navigator = env.navigator
        let available = PadKeyGate.isAvailable(sheetUp: navigator.sheet != nil, coverUp: navigator.cover != nil,
                                               selecting: env.selection.isActive)
            && !keys.isEditingText && !navigator.windowIsCovered && !navigator.layerIsUp
        let reviewing = navigator.visibleRoute == .triage(.undated)
        let commands = PadTaskKeys(
            isAvailable: available,
            hasRow: !reviewing && keys.focusedRow != nil,
            hasUndatedCard: reviewing && keys.trashUndatedCard != nil,
            move: { if free { keys.move($0) } },
            newTask: { if free { navigator.open(.capture(navigator.captureRequest)) } },
            complete: { complete() },
            flag: { if free, let task { env.actions.setFlagged(!task.isFlagged, for: [task]) } },
            flagTitle: task?.isFlagged == true ? "Unflag" : "Flag",
            open: { if free, let task { navigator.open(.taskDetail(task.id)) } },
            trash: { trash() },
            changeDate: nil,
            clear: { keys.clear() })
        content
            .environment(\.padKeys, keys)
            .focusedSceneValue(\.padTaskKeys, commands)
            .background {
                PadKeyCatcher(commands: commands, isActive: available) { navigator.windowCovered($0) }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .onChange(of: navigator.visibleRoute) { keys.clear() }
            .onChange(of: navigator.tab) { keys.clear() }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                if let field = $0.object as AnyObject? { keys.editing(field, began: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) {
                if let field = $0.object as AnyObject? { keys.editing(field, began: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) {
                if let field = $0.object as AnyObject? { keys.editing(field, began: false) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)) {
                if let field = $0.object as AnyObject? { keys.editing(field, began: false) }
            }
    }

    /// Nothing else has the window now, as the menu's items can still be
    /// chosen with a page's own sheet, an alert or a menu over it.
    private var free: Bool { PadKeyGate.live(in: PadWindowState.keyWindow, isAvailable: true).isInCharge }

    private var task: Block? {
        keys.focusedRow.flatMap { env.store.block(id: $0) }
    }

    /// E: ticks the row, or takes its tick back while it dwells.
    private func complete() {
        guard free, let task else { return }
        env.actions.toggle(task)
    }

    /// A No date card takes ⌘⌫. Elsewhere, ⌫ acts on the focused row.
    private func trash() {
        guard free else { return }
        if env.navigator.visibleRoute == .triage(.undated) {
            keys.trashUndatedCard?()
            return
        }
        guard let task else { return }
        if env.actions.trash([task]) { env.haptics.play(.warning) }
    }
}

// MARK: - Catching the keys

/// A responder that takes the Task keys while nothing else could want them
/// (`PadKeyGate`), ahead of a scroll view's own arrows: first responder only
/// then, and its keys looked up afresh for every key pressed. Its commands
/// carry their titles for the ⌘ overlay; the menu bar's Task menu lists the
/// same actions without the plain keys, which a menu would take even from a
/// sheet over the page.
private struct PadKeyCatcher: UIViewRepresentable {
    let commands: PadTaskKeys
    let isActive: Bool
    /// Whether something the navigator doesn't own covers the window, as it
    /// changes: the shell's keys and the Task menu stand down for it too.
    let covered: (Bool) -> Void

    func makeUIView(context: Context) -> PadKeyCatcherView { PadKeyCatcherView() }

    func updateUIView(_ view: PadKeyCatcherView, context: Context) {
        view.commands = commands
        view.covered = covered
        view.isActive = isActive
        view.reevaluate()
    }
}

/// `PadKeyCatcher`'s view.
final class PadKeyCatcherView: UIView {
    var commands: PadTaskKeys?
    var covered: ((Bool) -> Void)?
    var isActive = false
    /// The window was covered when last looked at.
    private var wasCovered = false
    /// The window's scene isn't in the foreground and active (the app
    /// switcher, Control Centre, another app over it): nothing to look at
    /// every second until it is again.
    private var sceneIsInactive = false
    /// Bumped as the window is looked at again, so only the latest look
    /// schedules the next.
    private var looks = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        let center = NotificationCenter.default
        for name in [UIAccessibility.voiceOverStatusDidChangeNotification, UIWindow.didBecomeKeyNotification,
                     UIWindow.didResignKeyNotification, UIFocusSystem.didUpdateNotification] {
            center.addObserver(self, selector: #selector(somethingChanged), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(sceneActivated), name: UIScene.didActivateNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneDeactivating), name: UIScene.willDeactivateNotification,
                           object: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var canBecomeFirstResponder: Bool { gate.isInCharge }

    // UIKit can request a keyboard for this responder as a menu opens.
    // Hardware shortcuts need no typing surface. A field that takes over
    // still supplies its own keyboard, including the selection's list picker.
    private let emptyInput = UIView(frame: .zero)
    override var inputView: UIView? { emptyInput }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            // Gone from its window (the layout changed, the scene went): it
            // looks no more, and nothing it saw covers anything now.
            looks += 1
            report(covered: false)
        } else {
            sceneIsInactive = window?.windowScene?.activationState != .foregroundActive
            reevaluate()
        }
    }

    @objc private func somethingChanged() { reevaluate() }

    @objc private func sceneActivated(_ note: Notification) { sceneChanged(note, inactive: false) }
    @objc private func sceneDeactivating(_ note: Notification) { sceneChanged(note, inactive: true) }

    /// The window's own scene went inactive, or came back: the looks stop,
    /// or start again.
    private func sceneChanged(_ note: Notification, inactive: Bool) {
        guard let scene = window?.windowScene, (note.object as? UIScene) === scene else { return }
        sceneIsInactive = inactive
        reevaluate()
    }

    /// Whether the window is looked at again a second after each look:
    /// while it's key in a scene in the foreground and active.
    static func keepsLooking(isKey: Bool, sceneIsInactive: Bool) -> Bool {
        isKey && !sceneIsInactive
    }

    /// Says whether the window is covered, as it changes.
    func report(covered isCovered: Bool) {
        guard isCovered != wasCovered else { return }
        wasCovered = isCovered
        covered?(isCovered)
    }

    /// Takes first responder while the gate is in charge and gives it up
    /// whenever it isn't, for whatever has the keys then. UIKit says nothing
    /// as a page's own sheet, an alert or a menu comes or goes, so while
    /// its window is key and its scene active it looks again every second
    /// (the presented chain and a shallow look for a menu); a window that
    /// isn't key, its scene going inactive or coming back, or focus moving,
    /// tells it when to look again.
    func reevaluate() {
        looks += 1
        let look = looks
        DispatchQueue.main.async { [weak self] in
            guard let self, look == looks, let window else { return }
            let gate = gate
            report(covered: PadWindowState.isCovered(window))
            if gate.isInCharge {
                if !isFirstResponder { becomeFirstResponder() }
            } else if isFirstResponder {
                resignFirstResponder()
            }
            guard Self.keepsLooking(isKey: window.isKeyWindow, sceneIsInactive: sceneIsInactive) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, look == looks else { return }
                reevaluate()
            }
        }
    }

    /// The gate as the window stands now.
    var gate: PadKeyGate {
        PadKeyGate.live(in: window, isAvailable: isActive, catcher: self, hasRow: commands?.hasRow == true,
                        hasUndatedCard: commands?.hasUndatedCard == true,
                        canChangeDate: commands?.changeDate != nil)
    }

    override var keyCommands: [UIKeyCommand]? {
        func command(_ key: PadKeyGate.Key, _ input: String, _ modifiers: UIKeyModifierFlags = [],
                     _ title: String, _ action: Selector) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
            command.discoverabilityTitle = title
            command.wantsPriorityOverSystemBehavior = PadKeyGate.wantsPriority(key)
            return command
        }
        func hidden(_ command: UIKeyCommand) -> UIKeyCommand {
            command.attributes = .hidden
            return command
        }
        return gate.keys.flatMap { key -> [UIKeyCommand] in
            switch key {
            case .down: [command(key, UIKeyCommand.inputDownArrow, [], "Next task", #selector(moveDown))]
            case .up: [command(key, UIKeyCommand.inputUpArrow, [], "Previous task", #selector(moveUp))]
            case .newTask: [command(key, " ", [], "New task", #selector(newTask))]
            case .complete: [command(key, "e", [], "Complete", #selector(complete))]
            case .flag: [command(key, "f", [], commands?.flagTitle ?? "Flag", #selector(flag))]
            case .open: [command(key, "\r", [], "Open", #selector(openRow))]
            case .changeDate: [command(key, "d", [], "Change date…", #selector(changeDate))]
            case .trash:
                // Only a deliberately focused row takes plain Delete. A
                // review card is always visible, so require Command there.
                [UIKeyCommand.inputDelete, "\u{8}", "\u{7F}"].flatMap { input in
                    let modified = command(key, input, .command, "Move to Trash", #selector(trash))
                    if commands?.hasUndatedCard == true {
                        return [input == UIKeyCommand.inputDelete ? modified : hidden(modified)]
                    }
                    let plain = command(key, input, [], "Move to Trash", #selector(trash))
                    return [input == UIKeyCommand.inputDelete ? plain : hidden(plain), hidden(modified)]
                }
            case .clear: [command(key, UIKeyCommand.inputEscape, [], "Deselect", #selector(clear))]
            }
        }
    }

    @objc private func moveDown() { commands?.move(1) }
    @objc private func moveUp() { commands?.move(-1) }
    @objc private func newTask() { commands?.newTask() }
    @objc private func flag() { commands?.flag() }
    @objc private func complete() { commands?.complete() }
    @objc private func openRow() { commands?.open() }
    @objc private func changeDate() { commands?.changeDate?() }
    @objc private func trash() { commands?.trash() }
    @objc private func clear() { commands?.clear() }
}

private extension UIWindow {
    /// The view holding the keyboard, if any.
    var firstResponderView: UIResponder? {
        func find(in view: UIView) -> UIResponder? {
            if view.isFirstResponder { return view }
            for sub in view.subviews { if let found = find(in: sub) { return found } }
            return nil
        }
        return find(in: self)
    }
}
