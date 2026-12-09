import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// The iPad's pointer, drag and drop and keys on a page's task rows
// (PLAN.md, `Pad`): rows drag onto the sidebar's lists to move there, onto
// Today to plan them for today, and onto a day of Calendar to date them, a
// page's selection travelling together; the arrow keys move a well from
// row to row, which Space completes, Return opens and ⌘⌫ moves to Trash.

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
                        if PadDrop.drop(ids, on: target, env: env) { env.haptics.play(.soft) }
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

private struct PadTaskRow: ViewModifier {
    let task: Block
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var keys
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        if let keys, !padPages.isEmpty {
            let focused = keys.taskID == task.id
            content
                .background {
                    if focused {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(OL.Tint.wellStrong.color)
                            .padding(.horizontal, -10)
                            .transition(.opacity)
                            .accessibilityHidden(true)
                    }
                }
                .animation(style.fading(OLStyle.snappy), value: focused)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { keys.report(task.id, frame: $0) }
                .onDisappear { keys.report(task.id, frame: nil) }
                .onDrag {
                    PadTaskDrag.provider(for: [task.id])
                } preview: {
                    PadDragPreview(title: task.displayTitle, count: 1)
                }
                // The keys scroll to it by its task.
                .id(task.id)
        } else {
            content
        }
    }
}

/// A lazy page's rows in order, said to the keys while the page is on show.
private struct PadRowOrder: ViewModifier {
    let rows: [PadRowEntry]
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var keys
    @State private var page = UUID()

    func body(content: Content) -> some View {
        if let keys, !padPages.isEmpty {
            content
                .onAppear { keys.setOrder(rows, for: page) }
                .onChange(of: rows) { keys.setOrder(rows, for: page) }
                .onDisappear { keys.setOrder(nil, for: page) }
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
/// arrow keys put their well on, which Space completes, Return opens and ⌘⌫
/// moves to Trash. The keys go top to bottom through the page's rows: as a
/// lazy page orders them from its data (`padRowOrder`), else as the rows
/// drawn report where they are (`padTaskRow`). When the row they're on goes
/// (done, moved, trashed), they stay in place, on the row that takes it.
@Observable
@MainActor
final class PadKeys {
    /// The row the keys are on.
    var taskID: UUID?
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

    /// A lazy page's rows, or nil as it goes. The keys' row, gone from it,
    /// gives way to the one in its place.
    func setOrder(_ rows: [PadRowEntry]?, for page: UUID) {
        let before = order
        orders.removeAll { $0.page == page }
        if let rows { orders.append((page, rows)) }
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
    let move: (Int) -> Void
    let complete: () -> Void
    let open: () -> Void
    let trash: () -> Void
    let changeDate: (() -> Void)?
    let clear: () -> Void
}

/// Which of the Task keys the window takes: none while something else has
/// the window (a sheet, a cover, an alert or menu presented over it,
/// Select's bar, a field typing), the arrows unless VoiceOver has them, and
/// the row's keys only while the arrows are on a row.
struct PadKeyGate: Equatable {
    enum Key: Hashable, CaseIterable {
        case down, up, complete, open, changeDate, trash, clear
    }

    /// No sheet, cover, selection or field has the keys (`isAvailable(...)`).
    var isAvailable: Bool
    /// A view controller is presented over the window: an alert, a
    /// confirmation dialog, a page's own sheet.
    var isPresenting = false
    var hasRow = false
    var canChangeDate = false
    var isVoiceOverRunning = false

    var keys: [Key] {
        guard isAvailable, !isPresenting else { return [] }
        var keys: [Key] = isVoiceOverRunning ? [] : [.down, .up]
        guard hasRow else { return keys }
        keys += [.complete, .open, .trash, .clear]
        if canChangeDate { keys.append(.changeDate) }
        return keys
    }

    static func isAvailable(sheetUp: Bool, coverUp: Bool, selecting: Bool, editingText: Bool) -> Bool {
        !sheetUp && !coverUp && !selecting && !editingText
    }

    /// Whether a view controller is presented over the key window.
    static var isPresentingOverWindow: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow)?.rootViewController?.presentedViewController != nil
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
                                               selecting: !navigator.dockHiders.isEmpty,
                                               editingText: keys.isEditingText)
        let commands = PadTaskKeys(
            isAvailable: available,
            hasRow: keys.focusedRow != nil,
            move: { if free { keys.move($0) } },
            complete: { complete() },
            open: { if free, let task { navigator.open(.taskDetail(task.id)) } },
            trash: { trash() },
            changeDate: nil,
            clear: { keys.clear() })
        content
            .environment(\.padKeys, keys)
            .focusedSceneValue(\.padTaskKeys, commands)
            .background {
                PadKeyCatcher(commands: commands, isActive: available)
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

    /// Nothing is presented over the window, as the menu's keys can still
    /// reach here under a page's own sheet or an alert.
    private var free: Bool { !PadKeyGate.isPresentingOverWindow }

    private var task: Block? {
        keys.focusedRow.flatMap { env.store.block(id: $0) }
    }

    /// Space: ticks the row, or takes its tick back while it dwells.
    private func complete() {
        guard free, let task else { return }
        env.actions.toggle(task)
    }

    /// ⌘⌫: the row to Trash, with Undo; the keys go on to the row in its place.
    private func trash() {
        guard free, let task else { return }
        if env.actions.trash([task]) { env.haptics.play(.warning) }
    }
}

// MARK: - Catching the keys

/// A responder that takes the Task keys ahead of the system's own uses of
/// them (a scroll view's arrows and Space), while nothing else has the
/// keyboard: first responder whenever no field is being typed in and no
/// sheet is up, its key commands hidden from the menus, where the Task
/// menu lists the same keys.
private struct PadKeyCatcher: UIViewRepresentable {
    let commands: PadTaskKeys
    let isActive: Bool

    func makeUIView(context: Context) -> CatcherView { CatcherView() }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.commands = commands
        view.isActive = isActive
    }

    final class CatcherView: UIView {
        var commands: PadTaskKeys?
        var isActive = false {
            didSet {
                if isActive {
                    claim()
                } else if isFirstResponder {
                    // Given up for whatever takes the keys now.
                    resignFirstResponder()
                }
            }
        }

        override var canBecomeFirstResponder: Bool { isActive }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            claim()
        }

        /// Becomes first responder when the keys are the page's, and nothing
        /// else (a field, a sheet's control) holds the keyboard.
        private func claim() {
            guard isActive, window != nil, !isFirstResponder else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, isActive, let window, !isFirstResponder else { return }
                if let current = window.firstResponderView, current !== self, current is UIKeyInput { return }
                becomeFirstResponder()
            }
        }

        /// The gate's keys, at the moment they're looked up.
        var gate: PadKeyGate {
            PadKeyGate(isAvailable: isActive, isPresenting: window?.rootViewController?.presentedViewController != nil,
                       hasRow: commands?.hasRow == true, canChangeDate: commands?.changeDate != nil,
                       isVoiceOverRunning: UIAccessibility.isVoiceOverRunning)
        }

        override var keyCommands: [UIKeyCommand]? {
            func command(_ input: String, _ modifiers: UIKeyModifierFlags = [], _ action: Selector) -> UIKeyCommand {
                let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
                command.wantsPriorityOverSystemBehavior = true
                command.attributes = .hidden
                return command
            }
            return gate.keys.flatMap { key -> [UIKeyCommand] in
                switch key {
                case .down: [command(UIKeyCommand.inputDownArrow, [], #selector(moveDown))]
                case .up: [command(UIKeyCommand.inputUpArrow, [], #selector(moveUp))]
                case .complete: [command(" ", [], #selector(complete))]
                case .open: [command("\r", [], #selector(openRow))]
                case .changeDate: [command("d", [], #selector(changeDate))]
                // ⌫ arrives as backspace or as delete, by keyboard.
                case .trash: [command(UIKeyCommand.inputDelete, .command, #selector(trash)),
                              command("\u{8}", .command, #selector(trash)),
                              command("\u{7F}", .command, #selector(trash))]
                case .clear: [command(UIKeyCommand.inputEscape, [], #selector(clear))]
                }
            }
        }

        @objc private func moveDown() { commands?.move(1) }
        @objc private func moveUp() { commands?.move(-1) }
        @objc private func complete() { commands?.complete() }
        @objc private func openRow() { commands?.open() }
        @objc private func changeDate() { commands?.changeDate?() }
        @objc private func trash() { commands?.trash() }
        @objc private func clear() { commands?.clear() }
    }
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
