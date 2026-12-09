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

/// A place that takes rows dropped on it (`PadDropTarget`), ringed in the
/// ink while they're over it. Calendar's row opens its page as rows rest on
/// it, as a spring-loaded folder does, so they land on a day there.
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
                .onDrop(of: target == .calendar ? [] : [PadTaskDrag.type], isTargeted: $targeted) { providers in
                    Task { @MainActor in
                        let ids = await PadTaskDrag.load(providers)
                        drop(ids, on: target)
                    }
                    return true
                }
                .olHaptic(.selection, trigger: targeted) { _, new in new }
        } else {
            content
        }
    }

    private func drop(_ ids: [UUID], on target: PadDropTarget) {
        let store = env.store
        let tasks = ids.compactMap { store.block(id: $0) }.filter { $0.isTask && $0.trashID == nil }
        guard !tasks.isEmpty else { return }
        let actions = env.actions
        switch target {
        case .today:
            actions.schedule(tasks, on: env.settings.calendar.startOfDay(for: env.now))
        case let .day(day):
            actions.schedule(tasks, on: day)
        case let .list(id):
            guard let list = store.list(id: id) else { return }
            actions.move(tasks, to: list)
        case .calendar:
            return
        }
        env.haptics.play(.soft)
    }
}

private extension PadDropTarget {
    var isDay: Bool { if case .day = self { true } else { false } }
}

// MARK: - A row on the iPad's page

extension View {
    /// A task row on a page of the iPad's main column: it drags (with the
    /// page's selection, when it's picked), sits on the keys' well while the
    /// arrow keys are on it, and reports where it is for them.
    func padTaskRow(_ task: Block) -> some View {
        modifier(PadTaskRow(task: task))
    }
}

private struct PadTaskRow: ViewModifier {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var keys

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
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { keys.report(task.id, frame: $0) }
                .onDisappear { keys.report(task.id, frame: nil) }
                .onDrag {
                    PadTaskDrag.provider(for: dragged)
                } preview: {
                    PadDragPreview(title: task.displayTitle, count: dragged.count)
                }
        } else {
            content
        }
    }

    /// The row's task.
    private var dragged: [UUID] { [task.id] }
}

/// What a dragged row looks like in hand: its title on a white pill, and
/// for several the count on a second card behind it.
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

/// Where the hardware keyboard is on the page on show (`Pad`): the row the
/// arrow keys put their well on, which Space completes, Return opens and ⌘⌫
/// moves to Trash. Rows report where they are as they draw
/// (`padTaskRow`); the keys go top to bottom through those on show, and
/// stay in place as the row they're on goes (done, moved, trashed), on the
/// row that takes its place.
@Observable
@MainActor
final class PadKeys {
    /// The row the keys are on.
    var taskID: UUID?
    /// Bumped to bring `taskID`'s row into view (`OLScreen`).
    private(set) var reveals = 0
    /// A text field or view has the keyboard: the keys are its.
    private(set) var isEditingText = false
    @ObservationIgnored private var frames: [UUID: CGRect] = [:]

    func report(_ id: UUID, frame: CGRect?) {
        let old = frames[id]
        frames[id] = frame
        guard frame == nil, taskID == id, let old else { return }
        // Its row went: the one now in its place, else the one before.
        let rows = rows
        taskID = rows.first { (frames[$0]?.minY ?? 0) >= old.minY - 1 } ?? rows.last
    }

    /// The rows on show, top to bottom.
    var rows: [UUID] {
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
        reveals += 1
    }

    /// The keys' row, while it's on show.
    var focusedRow: UUID? {
        guard let taskID, frames[taskID] != nil else { return nil }
        return taskID
    }

    func clear() {
        if taskID != nil { taskID = nil }
    }

    func editingChanged(_ editing: Bool) {
        if isEditingText != editing { isEditingText = editing }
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
    /// Off while a sheet is up or a field has the keyboard.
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

/// The workspace's keys: the Task menu's commands for the menu bar and the
/// ⌘ overlay, run on the row the well is on, and the well cleared as the
/// page changes. The same keys are caught first by `PadKeyCatcher`, as the
/// page's scroll view would otherwise take the arrows and Space for itself.
struct PadKeysHost: ViewModifier {
    let keys: PadKeys
    @Environment(PhoneEnvironment.self) private var env

    func body(content: Content) -> some View {
        let navigator = env.navigator
        let available = navigator.sheet == nil && navigator.cover == nil && !keys.isEditingText
        let commands = PadTaskKeys(
            isAvailable: available,
            hasRow: keys.focusedRow != nil,
            move: { keys.move($0) },
            complete: { complete() },
            open: { if let task { navigator.open(.taskDetail(task.id)) } },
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
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in
                keys.editingChanged(true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in
                keys.editingChanged(true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { _ in
                keys.editingChanged(false)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)) { _ in
                keys.editingChanged(false)
            }
    }

    private var task: Block? {
        keys.focusedRow.flatMap { env.store.block(id: $0) }
    }

    /// Space: ticks the row, or takes its tick back while it dwells.
    private func complete() {
        guard let task else { return }
        env.actions.toggle(task)
    }

    /// ⌘⌫: the row to Trash, with Undo; the keys go on to the row in its place.
    private func trash() {
        guard let task else { return }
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
            didSet { if isActive != oldValue || isActive { claim() } }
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

        override var keyCommands: [UIKeyCommand]? {
            guard isActive else { return nil }
            func command(_ input: String, _ modifiers: UIKeyModifierFlags = [], _ action: Selector) -> UIKeyCommand {
                let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
                command.wantsPriorityOverSystemBehavior = true
                command.attributes = .hidden
                return command
            }
            return [
                command(UIKeyCommand.inputDownArrow, [], #selector(moveDown)),
                command(UIKeyCommand.inputUpArrow, [], #selector(moveUp)),
                command(" ", [], #selector(complete)),
                command("\r", [], #selector(openRow)),
                command("d", [], #selector(changeDate)),
                command(UIKeyCommand.inputDelete, .command, #selector(trash)),
                // ⌫ arrives as backspace or as delete, by keyboard.
                command("\u{8}", .command, #selector(trash)),
                command("\u{7F}", .command, #selector(trash)),
                command(UIKeyCommand.inputEscape, [], #selector(clear)),
            ]
        }

        @objc private func moveDown() { commands?.move(1) }
        @objc private func moveUp() { commands?.move(-1) }
        @objc private func complete() { if commands?.hasRow == true { commands?.complete() } }
        @objc private func openRow() { if commands?.hasRow == true { commands?.open() } }
        @objc private func changeDate() { if commands?.hasRow == true { commands?.changeDate?() } }
        @objc private func trash() { if commands?.hasRow == true { commands?.trash() } }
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
