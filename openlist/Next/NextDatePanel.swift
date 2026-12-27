import SwiftUI

/// A task's date chip, D on the focused row, or the selection bar opens
/// the same panel. Browsing and editing a time are temporary until a pick.
struct NXDatePanelRequest: Equatable {
    let id = UUID()
    /// Manually browsed month, separate from the task's saved date.
    var month: Date?
    /// A time being edited. While this is set a day click moves the draft.
    var timeDraft: Date?
    /// Repeat and Reminder occupy this same panel. Back restores the
    /// month and keyboard position without changing the planned date.
    var schedule: TaskSchedulePicker.Section?
    /// The tasks it moves: the row's, or every selected row's.
    var ids: [UUID]
    /// What it hangs from (`NXDatePanelAnchor`), which reports its frame.
    var anchor: String
    /// Opened by D: 1–7 pick days and a letter starts typing, until the
    /// type box is clicked. Opened by a click, the type box has the keyboard.
    var byKey: Bool
    /// A row anchors its top, as the design's panel overlaps the row's foot;
    /// a chip anchors below itself.
    var hangsFromRow: Bool
    /// Edits the whole-day deadline independently of the planned day.
    var picksDeadline = false
    /// For the new-task row's task, not yet added (`ids` is empty): what's
    /// picked goes into its draft.
    var forNewTask = false
}

/// The names anchors report their frames under.
enum NXDatePanelAnchor {
    static func row(_ id: UUID) -> String { "row:\(id)" }
    static func deadline(_ id: UUID) -> String { "deadline:\(id)" }
    static func chip(_ id: UUID) -> String { "chip:\(id)" }
    /// The select bar's Date, which the panel rises from, centred over it.
    static let selectBar = "select-bar"
}

/// A character typed while the panel's type box didn't have the keyboard.
struct NXDatePanelSeed: Equatable {
    let id = UUID()
    let text: String
}

extension Workbench {
    /// Opens the date panel on `ids`, hanging from `anchor`.
    /// The deadline chip and Task ▸ Deadline… open it on Deadline.
    func openDatePanel(_ ids: [UUID], anchor: String, byKey: Bool = false, hangsFromRow: Bool = true, deadline: Bool = false) {
        // A done task has no date to change, and no deadline.
        let ids = tasks(ids).filter(Self.isSchedulable).map(\.id)
        guard !ids.isEmpty else { return }
        NXDocumentEditing.end()
        datePanelAnchor = nil
        datePanelSeed = nil
        datePanelHighlight = nil
        // It grows from its anchor once that has reported where it is.
        hints.record(.date)
        datePanel = NXDatePanelRequest(ids: ids, anchor: anchor, byKey: byKey, hangsFromRow: hangsFromRow, picksDeadline: deadline)
    }

    /// The select bar's Date: the panel on the selected rows, rising from
    /// the bar, centred over the button.
    func openSelectBarDatePanel(_ ids: [UUID]) {
        openDatePanel(ids, anchor: NXDatePanelAnchor.selectBar, hangsFromRow: false)
    }

    /// Closes it, shrinking back into what opened it.
    func closeDatePanel() {
        guard datePanel != nil else { return }
        withAnimation(NXMotion.panel(style)) { datePanel = nil }
        datePanelSeed = nil
        datePanelHighlight = nil
    }

    func datePanelCurrent(_ request: NXDatePanelRequest) -> TaskDateSelection {
        if request.forNewTask {
            let draft = newTaskDraft
            let snapshot = draft.snapshot(draft.captureParse())
            let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                                isSomeday: snapshot.isSomeday)
            return TaskDateSelection(when: when, deadline: draft.deadline, calendar: settings.calendar)
        }
        return TaskDateSelection(tasks: tasks(request.ids).filter(Self.isSchedulable), calendar: settings.calendar)
    }

    /// The arrows move through calendar days, including past dates and
    /// adjacent months. Browsing with the chevrons never selects a day.
    func moveDatePanelHighlight(by step: Int) {
        guard let request = datePanel else { return }
        let current = datePanelCurrent(request)
        let day = request.timeDraft ?? current.referenceDay(deadline: request.picksDeadline)
        let start = datePanelHighlight ?? (request.month ?? day).map { NXFormat.dayOffset($0) } ?? 0
        datePanelHighlight = start + step
        datePanel?.month = nil
    }

    func browseDatePanel(_ month: Date) {
        datePanelHighlight = nil
        datePanel?.month = month
    }

    /// Return picks the highlighted day. The clock editor confirms day and
    /// time together, even if the user hasn't touched the calendar.
    func applyDatePanelHighlight() {
        guard let request = datePanel else { return }
        let day = datePanelHighlight.map { NXFormat.day(offset: $0) }
        if let time = request.timeDraft {
            let date = day.map { NXFormat.day($0, at: time) } ?? time
            applyDatePanel(datePanelCurrent(request).timed(date, calendar: settings.calendar))
        } else if let day {
            applyDatePanel(.day(day), keepsTime: true)
        }
    }

    func editDatePanelTime(_ date: Date?) {
        guard datePanel?.picksDeadline == false else { return }
        datePanelHighlight = nil
        datePanel?.timeDraft = date
    }

    func editDatePanelSchedule(_ section: TaskSchedulePicker.Section) {
        guard let request = datePanel, request.ids.count == 1, !request.picksDeadline, request.timeDraft == nil else { return }
        datePanelSeed = nil
        datePanel?.schedule = section
    }

    func pickDatePanelDate(_ date: Date) {
        if let time = datePanel?.timeDraft {
            datePanel?.month = nil
            editDatePanelTime(NXFormat.day(date, at: time))
        } else {
            applyDatePanel(.day(date), keepsTime: true)
        }
    }

    /// Moves the tasks or sets their deadline, then closes. A day tapped or
    /// picked keeps each timed task's time (`keepsTime`); a typed one is
    /// exactly what was typed.
    func applyDatePanel(_ when: TaskWhen, keepsTime: Bool = false, recurrence: Recurrence? = nil) {
        guard let request = datePanel else { return }
        // A deadline is a day: Someday or no date sets none, and the panel stays.
        if request.picksDeadline, !when.isDeadlineDay || recurrence != nil { return }
        closeDatePanel()
        if request.forNewTask {
            var picked = when
            if keepsTime, !request.picksDeadline, let day = when.date, let current = datePanelCurrent(request).when {
                picked = current.moved(to: day, calendar: settings.calendar)
            }
            applyNewTaskDate(picked, deadline: request.picksDeadline)
            if let recurrence { newTaskDraft.setRepeat(recurrence) }
            return
        }
        // On the next turn, apart from the panel's closing transaction, so
        // the toast's own animated arrival isn't folded into it and lost.
        DispatchQueue.main.async { [weak self] in
            if request.picksDeadline {
                guard let day = when.date else { return }
                self?.setDeadline(request.ids, to: day)
            } else {
                self?.setWhen(request.ids, to: when, keepsTime: keepsTime, recurrence: recurrence)
            }
        }
    }

    /// Clear only the active property.
    func clearDatePanel() {
        guard let request = datePanel else { return }
        if request.forNewTask, request.picksDeadline {
            closeDatePanel()
            newTaskDraft.deadline = nil
            newTaskDraft.focusRequest += 1
        } else if request.picksDeadline {
            closeDatePanel()
            DispatchQueue.main.async { [weak self] in self?.setDeadline(request.ids, to: nil) }
        } else {
            applyDatePanel(.unscheduled)
        }
    }

    func toggleDatePanelDeadline() {
        guard datePanel != nil else { return }
        datePanel?.timeDraft = nil
        datePanel?.month = nil
        datePanel?.picksDeadline.toggle()
        datePanelHighlight = nil
    }

    /// 1–7 always mean today through six days from today, even when the
    /// calendar opens on a different month.
    func pickDatePanelDay(_ number: Int) {
        guard (1...7).contains(number), let request = datePanel else { return }
        datePanel?.month = nil
        datePanelHighlight = number - 1
        DispatchQueue.main.asyncAfter(deadline: .now() + (style.slides ? 0.18 : 0.05)) { [weak self] in
            guard let self, self.datePanel?.id == request.id, self.datePanel?.schedule == nil,
                  self.datePanelHighlight == number - 1 else { return }
            self.pickDatePanelDate(NXFormat.day(offset: number - 1))
        }
    }
}

/// The panel, laid over the main pane where its anchor is. It grows from
/// its anchor on a spring once the anchor has said where it is, and shrinks
/// back into it as it closes. A click anywhere else in the pane closes it,
/// as a popover's does.
struct NXDatePanelLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The task whose own window this layer is in, which shows only the
    /// panels that window's chips open; nil for the main window's, which
    /// shows only its own.
    var taskWindowID: UUID?
    @State private var panelHeight: CGFloat = 360
    @State private var dateHeight: CGFloat = 360
    /// No anchor reported in time: the panel opens centred instead.
    @State private var anchorless = false

    var body: some View {
        let workbench = env.workbench
        let request = workbench.datePanel.flatMap { NXDatePanelAnchor.shows($0.anchor, inTaskWindowOf: taskWindowID) ? $0 : nil }
        GeometryReader { geo in
            let pane = geo.frame(in: .global)
            let shown = request != nil && (workbench.datePanelAnchor != nil || anchorless)
            ZStack(alignment: .topLeading) {
                if request != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { workbench.closeDatePanel() }
                        .accessibilityHidden(true)
                }
                if shown, let request {
                    let width = min(NXDatePanel.width, max(0, pane.width - 24))
                    let place = placement(of: workbench.datePanelAnchor, in: pane, width: width, request: request)
                    // The transition scales the panel's frame before its
                    // offset, so its anchor is the chip's point in that frame.
                    let origin = CGPoint(x: place.offset.width + place.growth.x * width,
                                         y: place.offset.height + place.growth.y * panelHeight)
                    let anchor = UnitPoint(x: origin.x / max(1, width), y: origin.y / max(1, panelHeight))
                    NXDatePanel(request: request, compact: width < 400, availableHeight: pane.height - 24)
                        .frame(width: width)
                        .id(request.id)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                            panelHeight = height
                            if request.schedule == nil { dateHeight = height }
                        }
                        .offset(place.offset)
                        .transition(NXMotion.transition(.scale(scale: NXMotion.panelGrowth, anchor: anchor)
                                                            .combined(with: .opacity), style))
                }
            }
            .animation(NXMotion.panel(style), value: shown)
        }
        .task(id: request?.id) {
            anchorless = false
            guard request != nil else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled, workbench.datePanelAnchor == nil { anchorless = true }
        }
    }

    /// Right-aligned to the anchor, below it (over a row's foot, as the
    /// design's), or above it where the pane has no room below; and the
    /// point of the panel nearest the chip, which it grows from.
    private func placement(of anchor: CGRect?, in pane: CGRect, width: CGFloat, request: NXDatePanelRequest)
        -> (offset: CGSize, growth: UnitPoint) {
        let margin: CGFloat = 12
        let bottom = max(margin, pane.height - margin - panelHeight)
        guard let anchor else {
            return (CGSize(width: max(margin, (pane.width - width) / 2), height: min(90, bottom)), .top)
        }
        let local = anchor.offsetBy(dx: -pane.minX, dy: -pane.minY)
        // A row's panel ends where the row does; a details chip's starts
        // where the chip does, into the card it's in.
        let fromStart = NXDatePanelAnchor.isInDetails(request.anchor)
        let centred = request.anchor == NXDatePanelAnchor.selectBar
        let x = min(max(margin, centred ? local.midX - width / 2 : fromStart ? local.minX : local.maxX - width),
                    pane.width - width - margin)
        // Over a row's last 6pt, as the design's, or 6pt clear of a chip.
        let below = request.hangsFromRow ? local.maxY - 6 : local.maxY + 6
        let upperEdge = request.hangsFromRow ? local.minY + 6 : local.minY - 6
        // Keep the side of the row chosen by the calendar. A short Repeat
        // editor can expand in place without jumping across the task.
        let height = request.schedule == nil ? panelHeight : dateHeight
        let fitsBelow = below + height <= pane.height - margin ||
            (upperEdge - height < margin && local.midY < pane.height / 2)
        let y = min(bottom, max(margin, fitsBelow ? below : upperEdge - panelHeight))
        // The chip sits at the row's trailing end, its middle about 60pt in.
        let chipX = request.hangsFromRow ? local.maxX - 60 : local.midX
        let growth = UnitPoint(x: min(1, max(0, (chipX - x) / max(1, width))), y: fitsBelow ? 0 : 1)
        return (CGSize(width: x, height: y), growth)
    }
}

extension NX {
    /// The date panel's shadow, `0 24px 60px rgba(30,30,60,.2)`.
    static let panelShadow = dynamicAlpha(light: (0x1E1E3C, 0.2), dark: (0x000000, 0.6))
}

/// Holds a view's window, weakly, for what its SwiftUI needs of AppKit.
final class NXWindowBox {
    weak var window: NSWindow?
}

/// Reports the window it's drawn in into `box`.
struct NXWindowReader: NSViewRepresentable {
    let box: NXWindowBox

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.box = box
        return view
    }

    func updateNSView(_ nsView: Reader, context: Context) {
        nsView.box = box
        box.window = nsView.window
    }

    final class Reader: NSView {
        var box: NXWindowBox?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            box?.window = window
        }
    }
}
