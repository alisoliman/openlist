//
//  NextRow.swift
//  openlist
//

import SwiftData
import SwiftUI

/// How a screen wants its rows drawn.
struct NXRowOptions {
    /// Show the list chip, except for tasks in `listID`.
    var showList = true
    var listID: UUID?
    /// A label already visible in the page's filters.
    var filteredLabelID: UUID?
    /// The group's heading names the day, as Today's Due today does: a due
    /// chip leaves the day to it, so only a time shows.
    var dayInHeading = false
    /// The group's heading is the star, as Today's Starred: rows don't repeat it.
    var starInHeading = false
    /// The most chips a row shows; the rest fold into a "+N" chip, whose
    /// help and VoiceOver name them. The details card shows them all.
    var maxChips = 3
    /// The clock the due and done-ago chips read. Screens on a timeline pass its
    /// date so rows refresh with it; nil reads the time when the row draws.
    var now: Date?
    /// A done task's time shows among the chips, where its title has no room
    /// beside it on its line for `NXDoneAgo`.
    var doneChip = true
    /// The day and first calendar time of each row under a date in Upcoming.
    var timing: [UUID: UpcomingTasks.Timing] = [:]
}

/// A task row: rail, checkbox, text with strike, chips, selection mark and
/// open icon, and the glyph after its title that says it has a note.
struct NextTaskRow: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    var options = NXRowOptions()
    var depth = 0
    /// The room the title has, to tell whether the note glyph fits after it.
    @State private var titleWidth: CGFloat = 0

    var body: some View {
        let closing = env.workbench.closing[task.id]
        let glyph = NXNoteGlyph.kind(of: task)
        let emphasized = env.navigator.openTaskID == task.id
        let placement = glyph.map { _ in
            NXNoteGlyph.placement(afterTitle: task.displayTitle, width: titleWidth, emphasized: emphasized)
        }
        // A done task's time follows its struck title, in the secondary
        // ink, where the line has room for it; otherwise it's a chip.
        let ago = task.isCompleted && closing == nil
            ? task.completedAt.map { NXFormat.relative($0, now: options.now ?? .now) } : nil
        let agoX = ago.flatMap {
            NXDoneAgo.x(after: task.displayTitle, glyph: placement, width: titleWidth, text: $0, emphasized: emphasized)
        }
        var rowOptions = options
        if agoX != nil { rowOptions.doneChip = false }
        return NXTaskRowChrome(task: task, options: rowOptions, indent: CGFloat(depth) * 26) {
            NXStrikeText(text: task.displayTitle,
                         struck: closing ?? task.isCompleted,
                         closing: closing != nil,
                         dimmed: task.isCompleted && closing == nil,
                         weight: emphasized ? .semibold : .regular)
                // A glyph with no room after the last line takes the next.
                .padding(.bottom, placement?.wraps == true ? NXNoteGlyph.linePitch : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                .overlay(alignment: .topLeading) {
                    if let glyph, let placement {
                        NXNoteGlyph(kind: glyph, placement: placement) { env.workbench.inspect(task.id) }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let ago, let agoX {
                        NXDoneAgo(text: ago).offset(x: agoX, y: NXDoneAgo.titleTop)
                    }
                }
        }
    }
}

/// A done task's "just now" or "2 days ago" after its struck title, in the
/// metadata ink rather than a chip, on the title's first line.
struct NXDoneAgo: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: NXType.caption))
            .foregroundStyle(NX.textTertiary)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Done \(text)")
    }

    /// From the top of a screen row's title to the top of this text, so the
    /// two share a baseline.
    static let titleTop: CGFloat = {
        let size = NXEditor.bodyPointSize
        let leading = max(0, size * 1.45 - NX.lineHeight(size))
        return leading / 2 + NSFont.systemFont(ofSize: size).ascender.rounded() - NSFont.systemFont(ofSize: NXType.caption).ascender.rounded()
    }()

    /// The text's width.
    static func width(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NXType.caption)]).width)
    }

    /// Where it goes after a list document line's text laid out `width`
    /// wide, and the note glyph after it if any; nil without room for it.
    static func place(after content: NSAttributedString, glyph: NXNoteGlyph.Placement?, width: CGFloat,
                      topInset: CGFloat, text: String) -> CGPoint? {
        guard width > 1, glyph?.wraps != true else { return nil }
        let end = NXTextMeasure.end(of: content, width: width)
        let start = (glyph.map { $0.x + NXNoteGlyph.box } ?? end.x) + 8
        guard start + Self.width(text) <= width else { return nil }
        return CGPoint(x: start, y: topInset + end.baseline - NSFont.systemFont(ofSize: NXType.caption).ascender.rounded())
    }

    /// Where it starts after a one-line screen title `width` wide, and the
    /// note glyph after it if any; nil when the line has no room for it.
    static func x(after title: String, glyph: NXNoteGlyph.Placement?, width: CGFloat, text: String, emphasized: Bool) -> CGFloat? {
        guard width > 1, glyph?.wraps != true else { return nil }
        let line = NXStrikeText.lineWidth(title, emphasized: emphasized)
        let start = (glyph.map { $0.x + NXNoteGlyph.box } ?? line) + 8
        return start + Self.width(text) <= width ? start : nil
    }
}

/// Everything around a task row's title: the dwell rail, checkbox, chips,
/// selection mark and open icon, and the focus, selection, fresh and closing
/// states. Screens give it `NXStrikeText`; the list document its live text.
struct NXTaskRowChrome<Title: View, Buttons: View>: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let task: Block
    var options = NXRowOptions()
    var indent: CGFloat = 0
    /// Chips before the row's own, like the document's subtask progress.
    var leadingChips: [NXChipModel] = []
    /// Being written in the list document: the design's editing fill in
    /// place of the focused card.
    var editing = false
    /// The rowIn a fresh row plays, in milliseconds. `nil` plays none, for
    /// the list document, whose lines play their own whatever their kind.
    var entrance: Double? = 320
    /// The whole row drags. The list document's text keeps its own drag.
    var draggable = true
    /// The pointer tints the row, as the screens' grouped rows do. The list
    /// document's lines have no hover of their own.
    var hoverFill = true
    /// A click on the row around its title. `nil` is the workbench's click.
    var onClick: (() -> Void)?
    @ViewBuilder var title: () -> Title
    /// Buttons before the open icon, like the document's note button.
    @ViewBuilder var buttons: () -> Buttons
    @State private var hovering = false
    @State private var openHovering = false
    /// Set once a freshly captured row has played its rowIn entrance.
    @State private var entered = false

    private var workbench: Workbench { env.workbench }

    var body: some View {
        // A row's own update can come after its task is deleted, as a new
        // line's Escape takes it away, and before its list has dropped it.
        if task.modelContext != nil, !task.isDeleted { row }
    }

    @ViewBuilder private var row: some View {
        let id = task.id
        let closing = workbench.closing[id]
        let flying = workbench.flying.contains(id)
        let opened = env.navigator.openTaskID == id && !editing
        let focused = workbench.focusID == id || opened
        let selected = workbench.selection.contains(id)
        let fresh = workbench.fresh.contains(id)
        let entering = fresh && !entered && entrance != nil
        let restored = workbench.restored.contains(id)
        let freshChip = workbench.freshChip.contains(id)

        let outlined = opened && !selected
        HStack(alignment: .top, spacing: 0) {
            NXCheckbox(filled: task.isCompleted || closing != nil,
                       closing: closing, title: task.displayTitle) {
                // A line being written is left first, as a click on the box leaves it in the design.
                NXDocumentEditing.end()
                workbench.toggle(id)
            }
            // E only completes, as in the design; Task ▸ Reopen takes one back.
            .help(task.isCompleted || closing != nil ? "Reopen (⌘D)" : "Mark as done (E)")
            .nxToolKey("E", shown: (hovering || focused) && !editing && !task.isCompleted, x: 6)
            .frame(width: 26, alignment: .leading)
            // Centres the 16pt circle on the title's 20pt first line, as the design's 2px does.
            .padding(.top, 2)

            title()
                // The title takes what the chips leave and wraps into it.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            // Chips claim their natural width first and wrap onto trailing lines
            // when the row is too narrow, so none is ever hidden. They wrap early
            // only to keep a title that doesn't fit beside them its first 96pt,
            // where the design would squeeze it to nothing.
            NXChipFlow(spacing: 6, titleRoom: min(96, NXStrikeText.lineWidth(task.displayTitle, emphasized: opened))) {
                let chips = NXRowChips.capped(NXRowChips.chips(for: task, options: options, library: library, workbench: workbench),
                                              to: options.maxChips)
                ForEach(leadingChips + chips) { chip in
                    // A change pops every chip but the subtask count and done time; a new
                    // row pops all but those and its list and star.
                    let pops = chip.pops.plays(fresh: fresh, changed: freshChip)
                    if chip.id == "deadline" {
                        NXRowDeadline(task: task, now: options.now ?? .now, pill: true)
                    } else if chip.schedules {
                        NXScheduleChip(task: task, chip: chip, fresh: pops)
                    } else {
                        NXChip(chip: chip, fresh: pops)
                    }
                }
                buttons()
            }
            .padding(.top, 1)
            .padding(.leading, 8)
            .layoutPriority(1)
            // The open icon's height, which the chips' column used to hold,
            // so a row is still 32 pt with or without chips.
            Color.clear.frame(width: 0, height: 22)
        }
        .padding(.vertical, style.rowVerticalPadding)
        .padding(.leading, indent + (outlined ? NXListRowMetrics.openInset : 0))
        .padding(.horizontal, 10)
        // The open icon hangs just past the row's end, in the page's margin,
        // so the chips end on the same edge as the section heads' buttons
        // and the bars above them, and nothing moves as it comes and goes.
        .overlay(alignment: .topTrailing) {
            Button {
                // The details take the keys, not the line being written.
                NXDocumentEditing.end()
                workbench.inspect(task.id)
            } label: {
                // The design's 15 pt icon box inside its 3 pt padding: a 21 pt button.
                Image(systemName: "sidebar.right")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.07), radius: 6,
                                            padding: EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3),
                                            foreground: NX.ink(0.45), hoverForeground: NX.ink))
            .onHover { openHovering = $0 }
            // Out of sight at rest, so a screen of rows reads as their titles
            // and chips; it comes up with the pointer or the caret, and to
            // full strength under the pointer or on the focused row.
            .animation(NX.ease(140)) {
                $0.opacity(focused || openHovering ? 1 : hovering || editing ? 0.55 : 0)
            }
            // Return opens details from a focused row, not from a line being written.
            .help(editing ? "Open details" : "Open details (↩)")
            // Out of sight at rest, it's no Tab stop either: Return and ⌘↩ do what it does.
            .focusable(false)
            .accessibilityLabel("Open details")
            .nxToolKey("↩", shown: (hovering || focused || openHovering) && !editing)
            .padding(.top, style.rowVerticalPadding + 1)
            .offset(x: 21 + 4)
        }
        .background(alignment: .leading) {
            // Gone at once when the dwell ends or is cancelled, as the design's.
            if closing != nil { NXDrainRail(duration: style.dwell).transition(.identity) }
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            // The focused row takes the sidebar's selection fill, as a Mac
            // list's focus does, not a raised card; a selected row sits in
            // the select well (MacDragSelect, radius 11). Both are grey
            // whatever the accent. A row that just arrived or came back
            // eases its highlight out over 700ms on a layer of its own, as
            // the design's, and the pointer's wash follows the pointer at
            // once. Each animation covers only its colour, so a row that
            // resizes in the same update never drags its background.
            let chosen = focused && !selected && !editing && !opened
            let highlight = editing ? NX.ink(0.035) : !chosen && !selected && (fresh || restored) ? NX.highlightFill : Color.clear
            let washes = hovering && hoverFill && !editing && !focused && !selected && !fresh && !restored
            ZStack {
                shape.animation(NX.ease(editing ? 180 : 700)) { $0.foregroundStyle(highlight) }
                shape.animation(NX.ease(120)) { $0.foregroundStyle(chosen ? style.selectedFill : .clear) }
                RoundedRectangle(cornerRadius: NXRowWell.radius, style: .continuous)
                    .animation(NXMotion.hover) { $0.foregroundStyle(selected && !editing ? NX.selectedRow : .clear) }
                shape.animation(NXMotion.hover) { $0.foregroundStyle(washes ? NX.ink(0.03) : .clear) }
                NXOpenRowBackground(radius: 9, shown: outlined)
                    .animation(NXMotion.layout(style), value: opened)
            }
        }
        .animation(NXMotion.layout(style), value: opened)
        .contentShape(Rectangle())
        // rowIn: a freshly captured row slides down into place.
        .opacity(entering ? 0 : 1)
        .offset(y: entering ? -8 : 0)
        .scaleEffect(entering ? 0.99 : 1)
        .onAppear { if fresh { enter() } }
        .onChange(of: fresh) { _, isFresh in if isFresh, !entered { enter() } }
        // As the design's `opacity Tms ease, transform Tms cubic-bezier(0.4,0,0.2,1)`:
        // the closing dim and the fly's fade on CSS ease, only its slide and
        // shrink on the standard curve.
        .animation(style.ease(280)) { $0.opacity(flying ? 0 : closing != nil ? 0.62 : 1) }
        .animation(style.ease(280)) { $0.offset(x: flying ? -56 : 0).scaleEffect(flying ? 0.97 : 1) }
        .zIndex(editing ? 4 : focused ? 3 : 0)
        .onHover { hovering = $0 }
        .onTapGesture {
            if let onClick { onClick() } else { workbench.click(id, command: NXModifiers.command, shift: NXModifiers.shift) }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { workbench.inspect(id) })
        .contextMenu { NXTaskMenu(ids: workbench.selection.contains(id) ? Array(workbench.selection) : [id]) }
        .modifier(NXRowDrag(id: id, isEnabled: draggable))
        // D's date panel hangs from the row it was pressed on.
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
        // VoiceOver says a row in the multi-selection is selected, as the grey well shows it.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(NXTaskRowActions(task: task))
        .id(id)
    }

    private func enter() {
        guard let entrance else { entered = true; return }
        withAnimation(style.ease(entrance)) { entered = true }
    }
}

/// VoiceOver can reach the same actions without bringing up the hover tools.
struct NXTaskRowActions: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let task: Block

    func body(content: Content) -> some View {
        let workbench = env.workbench
        let id = task.id
        let done = task.isCompleted || workbench.closing[id] != nil
        content.accessibilityActions {
            Button(done ? "Reopen" : "Mark as done") {
                NXDocumentEditing.end()
                workbench.toggle(id)
            }
            if !done {
                Button("Change date") { workbench.openDatePanel([id], anchor: NXDatePanelAnchor.row(id)) }
            }
            Button(task.isFlagged ? "Unflag" : "Flag") { workbench.star([id]) }
            Button("Open details") { workbench.inspect(id) }
            Button("Move to list…") {
                NXDocumentEditing.end()
                workbench.clearSelection()
                workbench.detailsHaveKeys = false
                workbench.focusID = id
                workbench.pickListToMove()
            }
            Button("Move to Trash") { workbench.trash([id]) }
        }
    }
}

extension NXTaskRowChrome where Buttons == EmptyView {
    init(task: Block, options: NXRowOptions = NXRowOptions(), indent: CGFloat = 0,
         @ViewBuilder title: @escaping () -> Title) {
        self.init(task: task, options: options, indent: indent, title: title) { EmptyView() }
    }
}

/// Drags a whole row to a list in the sidebar, a day on the Calendar, or a
/// line of the list document, in this library's own payload: never text a
/// line could take in. A selected row takes the rows selected alongside it,
/// in screen order, as a line's grip does and as every other action acts on
/// the selection; what it lifts is `NXDragCard`.
struct NXRowDrag: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let id: UUID
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            // The card is drawn as the row is; the rows it carries are read
            // as the drag starts.
            let ids = draggedIDs
            content.onDrag { NXBlockDrag.provider(for: draggedIDs, session: env.navigator.blockDragSessionID) } preview: {
                NXDragCard(title: env.store.block(id: ids.first ?? id)?.displayTitle ?? "", count: ids.count)
            }
        } else {
            content
        }
    }

    private var draggedIDs: [UUID] {
        let workbench = env.workbench
        guard workbench.selection.contains(id) else { return [id] }
        let selected = workbench.selectedVisibleIDs
        return selected.contains(id) ? selected : [id]
    }
}

/// What a drag lifts (MacDragSelect): a white card turned 2° with the first
/// task's ring and title and, when more go with it, their count in an ink
/// badge and a second card peeking out behind. The rows stay in their places.
struct NXDragCard: View {
    static let width: CGFloat = 280
    let title: String
    let count: Int
    /// A heading or text line a document's grip drags has no ring.
    var isTask = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if count > 1 {
                shape.fill(NX.rowRaised)
                    .opacity(0.6)
                    // 0 6px 18px rgba(30,30,60,.12)
                    .shadow(color: NX.raisedShadow, radius: 9, y: 6)
                    .frame(width: Self.width, height: 42)
                    .rotationEffect(.degrees(3))
                    .offset(x: 8, y: 8)
            }
            HStack(spacing: 10) {
                if isTask {
                    Circle().strokeBorder(NX.openRing, lineWidth: 1.5).frame(width: 16, height: 16)
                }
                Text(title)
                    .font(.system(size: NXType.subhead))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if count > 1 {
                    Text("\(count)")
                        .font(.system(size: NXType.callout, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(NX.onPrimary)
                        .padding(.horizontal, count > 9 ? 6 : 0)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(NX.ink, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .frame(width: Self.width, height: 42)
            .background(NX.rowRaised, in: shape)
            // 0 14px 34px rgba(30,30,60,.22)
            .shadow(color: NX.dragShadow, radius: 17, y: 14)
        }
        .rotationEffect(.degrees(-2))
        // Room for the turn and the shadow in the drag's image.
        .padding(30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count > 1 ? "\(title) and \(count - 1) more" : title)
    }
}

extension NX {
    /// The lifted card's shadow, `0 14px 34px rgba(30,30,60,.22)`.
    static let dragShadow = dynamicAlpha(light: (0x1E1E3C, 0.22), dark: (0x000000, 0.6))
}

/// The rows a drag carries, readable only by this app.
enum NXBlockDrag {
    static func provider(for ids: [UUID], session: UUID) -> NSItemProvider {
        let payload = DragPayload.encodeBlocks(ids, session: session)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: DragPayload.blockTypeIdentifier, visibility: .ownProcess) { load in
            load(Data(payload.utf8), nil)
            return nil
        }
        return provider
    }
}

/// The select well a selected row sits in (MacDragSelect).
enum NXRowWell {
    static let radius: CGFloat = 11
}

/// Task text with an animated strike-through line.
struct NXStrikeText: View {
    @Environment(\.nextStyle) private var style
    let text: String
    let struck: Bool
    let closing: Bool
    let dimmed: Bool
    var size: CGFloat = NXEditor.bodyPointSize
    /// A done title's colour, and its strike's; the rows set both in
    /// the secondary ink.
    var dimmedColor: Color = NX.ink(0.42)
    var strikeColor: Color = NX.ink(0.36)
    /// 600 on a row whose details are open (MacTask).
    var weight: Font.Weight = .regular

    var body: some View {
        // The design's 1.45 line height: the extra leading goes between lines
        // and, halved, above the first and below the last, as CSS places it.
        let line = NX.lineHeight(size)
        let leading = max(0, size * 1.45 - line)
        Text(text)
            .font(.system(size: size, weight: weight))
            .lineSpacing(leading)
            .foregroundStyle(dimmed ? dimmedColor : NX.ink)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    // The strike's top edge sits at 52% of the first line. Only
                    // its width moves, as the design's: its colour changes at
                    // once, so a row reopened in its dwell undraws in grey.
                    Rectangle()
                        .fill(closing ? style.accentMark : strikeColor)
                        .frame(width: geo.size.width + 2, height: 1.5)
                        .mask(alignment: .leading) {
                            Capsule()
                                .frame(width: struck ? geo.size.width + 2 : 0)
                                .animation(style.ease(400), value: struck)
                        }
                        .offset(y: min(geo.size.height, line) * 0.52)
                }
                .allowsHitTesting(false)
            }
            .padding(.vertical, leading / 2)
    }

    /// The width `text` needs to sit on one line at `size`.
    static func lineWidth(_ text: String, size: CGFloat = NXEditor.bodyPointSize, emphasized: Bool = false) -> CGFloat {
        // Each row asks on every redraw, and measuring lays the text out.
        let key = LineWidthKey(text: text, size: size, emphasized: emphasized)
        if let width = lineWidths[key] { return width }
        if lineWidths.count >= 4096 { lineWidths.removeAll(keepingCapacity: true) }
        let font = NSFont.systemFont(ofSize: size, weight: emphasized ? .semibold : .regular)
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        lineWidths[key] = width
        return width
    }

    private struct LineWidthKey: Hashable {
        var text: String
        var size: CGFloat
        var emphasized: Bool
    }

    private static var lineWidths: [LineWidthKey: CGFloat] = [:]
}

/// A row whose details are open beside the page (MacTask): white, ringed
/// 1.5pt in the ink, fading in and out with the row's move.
struct NXOpenRowBackground: View {
    let radius: CGFloat
    let shown: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(NX.rowRaised)
            .overlay(shape.strokeBorder(NX.ink, lineWidth: 1.5))
            .opacity(shown ? 1 : 0)
            // A fade of its own, which Reduce Motion keeps as the row stays put.
            .animation(NXMotion.fade, value: shown)
            .accessibilityHidden(true)
    }
}

/// The round checkbox with its pop, tick and completion ring.
struct NXCheckbox: View {
    @Environment(\.nextStyle) private var style
    let filled: Bool
    let closing: Bool?
    /// Spoken with the action, e.g. "Complete Buy milk".
    var title = ""
    var size: CGFloat = 16
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                // The design's row box: its fill's `background 200*ms ease`, and
                // its outline's `border-color 160ms ease` whatever the Motion
                // setting. A tick is the ink's, settling or done.
                Circle()
                    .animation(NXMotion.state(style)) {
                        $0.foregroundStyle(filled ? NX.ink : .clear)
                    }
                Circle()
                    .strokeBorder(lineWidth: 1.5)
                    .animation(NX.ease(160)) {
                        $0.foregroundStyle(filled ? .clear : NX.openRing)
                    }
                // The design's row tick: a 140ms fade and a spring.
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.6, weight: .heavy))
                    .foregroundStyle(NX.onPrimary)
                    .animation(NX.ease(140)) { $0.opacity(filled ? 1 : 0) }
                    // The tick springs in (`NXMotion.bouncy`), or fades with Reduce Motion.
                    .animation(NXMotion.tick(style)) { $0.scaleEffect(filled || !style.slides ? 1 : 0.3) }
                    .accessibilityHidden(true)
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(NXPressStyle())
        // Filled covers the completion dwell too; clicking then cancels it, so it reads as Reopen.
        .accessibilityLabel("\(filled ? "Reopen" : "Mark as done"), \(title.isEmpty ? "task" : title)")
        // Its value says whether it's done: "selected" is for a row's selection.
        .accessibilityValue(closing != nil ? "Completing" : filled ? "Completed" : "Open")
    }
}

/// The accent rail that drains while a finished row waits to settle.
struct NXDrainRail: View {
    @Environment(\.nextStyle) private var style
    let duration: Double
    @State private var drained = false

    var body: some View {
        Capsule()
            .fill(style.accentMark)
            .frame(width: 2.5)
            .scaleEffect(x: 1, y: drained ? 0 : 1, anchor: .top)
            .padding(.vertical, 5)
            .onAppear { withAnimation(.linear(duration: duration)) { drained = true } }
    }
}

// MARK: - Chips

/// The row's chip column, laid out like the design's `flex-wrap: wrap;
/// justify-content: flex-end`: one line at natural width while it fits, then
/// further lines, each aligned to the trailing edge. Items keep their order.
struct NXChipFlow: Layout {
    var spacing: CGFloat = 6
    /// Room the chips leave beside them by wrapping sooner, so a narrow row's
    /// title stays readable. Given up only when one chip needs it.
    var titleRoom: CGFloat = 0

    private struct Line {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, width: proposal.width.map { $0 - titleRoom } ?? .infinity)
        guard !lines.isEmpty else { return .zero }
        return CGSize(width: lines.map(\.width).max() ?? 0,
                      height: lines.map(\.height).reduce(0, +) + spacing * CGFloat(lines.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        // Wrapping at the widest line reproduces the lines sizeThatFits chose.
        for line in lines(subviews, width: bounds.width) {
            var x = bounds.maxX - line.width
            for (index, size) in line.items {
                // Centred on the line, as the design's align-items: center.
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private func lines(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            // Half a point of slack so rounding never wraps a line that fits.
            if !line.items.isEmpty, line.width + spacing + size.width > width + 0.5 {
                lines.append(line)
                line = Line()
            }
            line.width += (line.items.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.items.append((index, size))
        }
        if !line.items.isEmpty { lines.append(line) }
        return lines
    }
}

/// A task's date chip as a button: it opens the date panel under
/// itself, so a date changes where it shows. Each change is the
/// workbench's, with its Undo and toast.
struct NXScheduleChip: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    let chip: NXChipModel
    var fresh = false
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        let anchor = NXDatePanelAnchor.chip(task.id)
        let presented = workbench.datePanel?.anchor == anchor
        Button {
            if presented { workbench.closeDatePanel(); return }
            let ids = workbench.selection.contains(task.id) ? workbench.selectedVisibleIDs : [task.id]
            workbench.openDatePanel(ids, anchor: anchor, hangsFromRow: false)
        } label: {
            NXChip(chip: chip, fresh: fresh)
                // A wash under the chip's own fill.
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .animation(NXMotion.hover) { $0.foregroundStyle(NX.ink(hovering ? 0.07 : 0)) }
                }
                // While its panel is open, the date in the ink, as the rows draw it.
                .overlay {
                    if presented {
                        HStack(spacing: 5) {
                            Image(systemName: "calendar").font(.system(size: NXGlyph.chip, weight: .semibold))
                            Text(task.when.label()).font(.system(size: NXType.caption, weight: .semibold))
                                .lineLimit(1).fixedSize()
                        }
                        .foregroundStyle(NX.onPrimary)
                        .padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                        .background(NX.ink, in: Capsule())
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
        .onHover { hovering = $0 }
        .help("Change the date (D)")
        .accessibilityLabel("Date: \(chip.label)")
        .accessibilityHint("Changes the date")
        .modifier(NXDatePanelAnchorReport(anchor: anchor))
    }
}

/// Reports a view's frame in the window while the date panel hangs from it.
struct NXDatePanelAnchorReport: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let anchor: String

    func body(content: Content) -> some View {
        let workbench = env.workbench
        // Measured only while the panel hangs here, from the moment it opens.
        content.background {
            if workbench.datePanel?.anchor == anchor {
                Color.clear.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                    if workbench.datePanelAnchor != frame { workbench.datePanelAnchor = frame }
                }
            }
        }
    }
}

/// A deadline stays visible beside the tools, with its own date-panel anchor.
struct NXRowDeadline: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let now: Date
    var pill = false
    var detailsAnchor: String?

    var body: some View {
        if let day = task.deadline, !task.isCompleted {
            let anchor = detailsAnchor ?? NXDatePanelAnchor.deadline(task.id)
            let workbench = env.workbench
            let open = workbench.datePanel?.anchor == anchor
            let words = TaskDeadline.label(day, now: now)
            Button {
                if open { workbench.closeDatePanel(); return }
                let selected = detailsAnchor == nil && workbench.selection.contains(task.id)
                workbench.openDatePanel(selected ? workbench.selectedVisibleIDs : [task.id], anchor: anchor,
                                        hangsFromRow: false, deadline: true)
            } label: {
                Text(words)
                    .font(.system(size: NXType.body))
                    .monospacedDigit()
                    .foregroundStyle(NX.deadline)
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: words)
                    .padding(.horizontal, pill ? 10 : 0)
                    .frame(height: pill ? 28 : 20)
                    .background(pill || open ? NX.deadlineWash : .clear, in: Capsule())
                    .nxDeadlineOpen(open)
                    .contentShape(Rectangle())
            }
            .fixedSize()
            .buttonStyle(NXPressable(.dim))
            .help("Change the deadline")
            .accessibilityHint("Changes the deadline")
            .modifier(NXDatePanelAnchorReport(anchor: anchor))
        }
    }
}

extension View {
    /// An open deadline chip, the one the date panel hangs from, is ringed
    /// in the deadline's red, 1 pt, over its wash, as an open chip is in ink.
    func nxDeadlineOpen(_ open: Bool) -> some View {
        overlay {
            Capsule().strokeBorder(NX.deadline, lineWidth: 1)
                .opacity(open ? 1 : 0)
                .animation(NXMotion.hover, value: open)
                .allowsHitTesting(false)
        }
    }
}

enum NXRowChips {
    @MainActor
    static func chips(for task: Block, options: NXRowOptions, library: NextLibrary, workbench: Workbench) -> [NXChipModel] {
        var chips: [NXChipModel] = []
        let done = task.isCompleted
        let now = options.now ?? .now
        // The list as its glyph alone, and only on a task of its own: a
        // subtask is in its parent's list.
        if options.showList, task.listID != options.listID, let list = library.list(task.listID),
           task.parentID.flatMap({ workbench.store.block(id: $0) })?.isTask != true {
            chips.append(NXChipModel(id: "list", label: list.displayTitle, glyph: list, pops: .onChange, glyphOnly: true))
        }
        for id in task.labelIDs where id != options.filteredLabelID {
            if let label = library.label(id) {
                chips.append(NXChipModel(id: "label-\(id)", label: label.name, tone: .label(label.nxColor)))
            }
        }
        if let recurrence = task.recurrence {
            chips.append(NXChipModel(id: "repeat", label: recurrence.displayText, icon: "repeat"))
        }
        let timing = options.timing[task.id]
        if !done, timing?.time == nil, workbench.isPlanned(task) {
            // Neutral: being on the calendar is information, not a call to act.
            let minutes = task.schedulingEstimateMinutes
            chips.append(NXChipModel(id: "planned", label: minutes > 0 ? "\(minutes)m" : "Planned",
                                     icon: "calendar.badge.clock"))
        }
        if !done, let deadline = task.deadline {
            chips.append(NXChipModel(id: "deadline", label: TaskDeadline.label(deadline, now: now)))
        }
        if !done, let time = timing?.time {
            chips.append(NXChipModel(id: "time", label: NXFormat.clock(time), icon: "clock"))
        } else if !done, timing?.coversPlannedDay == true, task.isEvening {
            chips.append(NXChipModel(id: "time", label: "Evening", icon: "moon"))
        }
        if !done, timing?.coversPlannedDay != true, let due = due(task, now: now, dayInHeading: options.dayInHeading) {
            chips.append(due)
        }
        // The one flag, which an older library's priority reads as.
        if task.isFlagged, !options.starInHeading {
            chips.append(NXChipModel(id: "star", label: "", icon: "flag.fill", tone: .accent, pops: .onChange))
        }
        // Snoozed, or deferred, to a day still ahead: when it's back.
        if !done, let until = task.deferredUntil, InboxPolicy.isSnoozed(task, now: now) {
            chips.append(NXChipModel(id: "snoozed", label: "Until \(NXFormat.dueLabel(until, now: now))", icon: "moon.zzz"))
        }
        if done, options.doneChip, let at = task.completedAt {
            chips.append(NXChipModel(id: "done", label: NXFormat.relative(at, now: now), pops: .never))
        }
        return chips
    }

    /// A plan in secondary ink, even on an earlier day. Today or a day
    /// already named by the heading needs only the time.
    static func due(_ task: Block, now: Date, dayInHeading: Bool = false) -> NXChipModel? {
        guard let due = task.dueDate, !task.when.repeatsDeadline(task.deadline) else { return nil }
        let offset = NXFormat.dayOffset(due, now: now)
        if dayInHeading, offset >= 0, !task.includesTime { return nil }
        let timeOnly = task.includesTime && (offset == 0 || (dayInHeading && offset > 0))
        return NXChipModel(id: "due", label: timeOnly ? NXFormat.clock(due) : task.when.label(now: now),
                           icon: task.includesTime ? "clock" : "calendar", tone: .accent, schedules: true)
    }

    /// Keep a deadline before any other chip.
    private static func rank(_ chip: NXChipModel) -> Int {
        switch chip.id {
        case "deadline": -1
        case "due", "time", "done", "snoozed": 0
        case "list": 1
        case "star": 3
        default: chip.id.hasPrefix("label-") ? 4 : 5
        }
    }

    /// `chips` with at most `limit` of them, in their own order, the rest
    /// folded into one "+N" chip that names them under the pointer and to
    /// VoiceOver.
    static func capped(_ chips: [NXChipModel], to limit: Int) -> [NXChipModel] {
        guard limit > 0, chips.count > limit else { return chips }
        let kept = Set(chips.indices.sorted { (rank(chips[$0]), $0) < (rank(chips[$1]), $1) }.prefix(limit))
        let folded = chips.indices.filter { !kept.contains($0) }.map { chips[$0] }
        let names = folded.map(\.spokenName).joined(separator: ", ")
        var more = NXChipModel(id: "more", label: "+\(folded.count)", pops: .never)
        more.help = names
        more.spoken = "\(folded.count) more: \(names)"
        return chips.indices.filter(kept.contains).map { chips[$0] } + [more]
    }
}

// MARK: - Groups

/// A titled run of rows on Today, Tasks, a list or a label.
struct NXGroup: Identifiable {
    var id: String
    var title: String = ""
    var icon: String?
    var color: Color = NX.ink(0.45)
    var glyph: TaskList?
    var rows: [Block]
    /// Today's task outline; other grouped screens keep their flat rows.
    var rowDepths: [UUID: Int] = [:]
    /// An agenda count when some rows only provide subtask context.
    var taskCount: Int?
    var showsCountWhenExpanded = true
    var showHead = true
    var collapsible = false
    /// Whether the group starts open, until the user folds it this session.
    var defaultOpen = true
    /// A Completed group, on Today, a list or a label. These fold as one, as
    /// the design's completedOpen, so the last fold shows on every screen.
    var completed = false
    /// The list a Completed group sits under, whose own new choice there
    /// shows over the last fold.
    var listID: UUID?
    var emptyText = ""
    /// Its heading names the day, so its rows' due chips leave it out.
    var dayInHeading = false
    /// Its heading is the star, so its rows don't repeat it.
    var starInHeading = false
    var actionLabel: String?
    var action: (() -> Void)?
}

extension NXGroup {
    /// Whether the group shows its rows. A Completed group follows the fold
    /// they share (`NXCompletedFold`); another's own fold flips its default,
    /// which is the same wherever it shows.
    @MainActor
    func isOpen(in workbench: Workbench) -> Bool {
        guard collapsible else { return true }
        if completed {
            return NXCompletedFold.isOpen(workbench.completedFold, default: defaultOpen, list: listID)
        }
        return defaultOpen != workbench.collapsedGroups.contains(id)
    }

    @MainActor
    func toggle(in workbench: Workbench) {
        guard collapsible else { return }
        if completed {
            workbench.completedFold = NXCompletedFold(open: !isOpen(in: workbench))
        } else if workbench.collapsedGroups.contains(id) {
            workbench.collapsedGroups.remove(id)
        } else {
            workbench.collapsedGroups.insert(id)
        }
    }
}

struct NXGroupView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let group: NXGroup
    var options = NXRowOptions()

    /// The screen's row options, with what this group's heading already says.
    private var rowOptions: NXRowOptions {
        var options = options
        options.dayInHeading = options.dayInHeading || group.dayInHeading
        options.starInHeading = options.starInHeading || group.starInHeading
        return options
    }

    var body: some View {
        let open = group.isOpen(in: env.workbench)
        VStack(alignment: .leading, spacing: 0) {
            if group.showHead { head(open: open) }
            if open {
                // Lazy, as the list document is: Tasks can hold thousands of
                // rows, and only the ones on screen need building.
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(group.rows, id: \.id) { task in
                        // Rows come and go at once, as the design's, however the
                        // change was animated: only a fresh row plays its own rowIn.
                        NextTaskRow(task: task, options: rowOptions, depth: group.rowDepths[task.id] ?? 0)
                            .transition(.identity)
                    }
                    if group.rows.isEmpty, !group.emptyText.isEmpty {
                        // 13/1.4: the extra leading between lines
                        // and, halved, above the first and below the last.
                        let leading = NXType.body * 1.4 - NX.lineHeight(NXType.body)
                        HStack(spacing: 8) {
                            Text(group.emptyText)
                                .font(.system(size: NXType.body))
                                .foregroundStyle(NX.textTertiary)
                                .lineSpacing(leading)
                            // A headless group's action has nowhere else to go.
                            if !group.showHead, let label = group.actionLabel, let action = group.action {
                                Button(label, action: action)
                                    .font(.system(size: NXType.callout, weight: .semibold))
                                    .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.09), rest: NX.ink(0.05),
                                                                    radius: 6, padding: EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8),
                                                                    foreground: NX.textSecondary, hoverForeground: NX.ink))
                            }
                        }
                        .padding(.vertical, 10 + leading / 2)
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.top, 16)
    }

    private func head(open: Bool) -> some View {
        HStack(spacing: 7) {
            // VoiceOver reads the title and count as one heading, a button
            // that folds the group when it folds; Tab reaches it with
            // Keyboard navigation on, and Space folds it.
            let title = HStack(spacing: 7) {
                Group {
                    if let glyph = group.glyph {
                        NXListGlyph(list: glyph, size: 13)
                    } else if let icon = group.icon {
                        Image(systemName: icon).font(.system(size: NXType.callout, weight: .semibold)).foregroundStyle(group.color)
                    }
                }
                .accessibilityHidden(true)
                Text(group.title)
                    .font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(group.title)
                if !group.completed, !group.rows.isEmpty, group.showsCountWhenExpanded || !open {
                    Text("\(group.taskCount ?? group.rows.count)")
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .monospacedDigit()
                        .contentTransition(NXMotion.number(style))
                }
                if group.collapsible {
                    Image(systemName: "chevron.right")
                        .font(.system(size: NXType.micro, weight: .semibold))
                        .foregroundStyle(NX.ink(0.36))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        // Only the chevron turns, in the design's 180ms whatever the
                        // Motion setting; the rows show or go at once, as its do.
                        .animation(NX.ease(180), value: open)
                        .accessibilityHidden(true)
                }
            }
            if group.collapsible {
                Button(action: toggle) { title }
                    .buttonStyle(NXBareButtonStyle(radius: 6))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityValue(open ? "Expanded" : "Collapsed")
            } else {
                title
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            if let label = group.actionLabel, let action = group.action {
                Button(action: action) {
                    // The design's 600 11/1, so the button is 21 pt and the head 33.
                    Text(label).padding(.vertical, (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
                }
                .font(.system(size: NXType.caption, weight: .semibold))
                // Grey, as the page's secondary buttons: the accent is kept for the one primary action.
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.09), rest: NX.ink(0.05), radius: 6,
                                                padding: EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8),
                                                foreground: NX.textSecondary, hoverForeground: NX.ink))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }

    private func toggle() { group.toggle(in: env.workbench) }
}

/// What a task's details change in their own ⋯ menu: no Open Details,
/// their planning after Find a Slot, and the note written in them.
struct NXTaskMenuDetails {
    let place: NXDetailsPlace
    var planning: AnyView
    /// Edit Note and Add Note: the details' own note takes the keyboard.
    var writeNote: () -> Void
}

/// Right-click actions for a row or the current selection, and a task's
/// details' ⋯ (`NXTaskMenuDetails`).
struct NXTaskMenu: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let ids: [UUID]
    /// The details' own menu, for the task they show.
    var details: NXTaskMenuDetails?
    /// Before what shows in the main window (a task's details, Focus, a
    /// copy, Use as Template…): from a task's own window, the main window
    /// comes forward, opened again if it was closed.
    var showMain: (() -> Void)?
    /// Where Change Date… and Deadline… hang the date panel when it isn't
    /// the row's place in the main window: a step in its task's details.
    var dateAnchor: String?

    var body: some View {
        let workbench = env.workbench
        let tasks = workbench.tasks(ids)
        // A task in the completion dwell isn't completed yet; Reopen cancels the pending completion.
        let pending = tasks.filter { workbench.closing[$0.id] != nil }.map(\.id)
        let completed = tasks.filter(\.isCompleted).map(\.id)
        if tasks.count > pending.count + completed.count {
            Button("Mark as Done", systemImage: "checkmark.circle") { workbench.complete(ids) }
        }
        if details == nil, tasks.count == 1, let task = tasks.first, env.chatGPT.connected,
           env.store.canHandOff(task), pending.isEmpty {
            Button(env.chatGPT.handoffs[task.id]?.label ?? "Hand Off…", systemImage: "paperplane") {
                showMain?()
                workbench.handoffRequest = task.id
                workbench.inspect(task.id)
            }
        }
        if !pending.isEmpty || !completed.isEmpty {
            Button("Reopen", systemImage: "arrow.uturn.backward.circle") {
                if !pending.isEmpty { workbench.cancelClosing(pending) }
                // One Undo step for the whole selection.
                workbench.reopen(completed)
            }
        }
        // A done task has no date to change, as the date panel says: off
        // when every target is done.
        let state = NXCommandState(env: env, targets: tasks)
        ForEach(NXCommandAction.dates, id: \.self) { action in
            Button(action.menuTitle(state), systemImage: action.symbol) {
                if let dateAnchor, action == .changeDate || action == .deadline {
                    workbench.openDatePanel(ids, anchor: dateAnchor, hangsFromRow: false, deadline: action == .deadline)
                } else if let details, let task = tasks.first, action == .changeDate || action == .deadline {
                    let part = action == .changeDate ? "date" : task.deadline == nil ? "add" : "deadline"
                    let anchor = NXDatePanelAnchor.details(task.id, part, in: details.place)
                    workbench.openDatePanel(ids, anchor: anchor, hangsFromRow: false, deadline: action == .deadline)
                } else {
                    NXCommandPanel.perform(action, on: ids, env: env)
                }
            }
            .disabled(!action.isEnabled(state))
        }
        // Both skip completed tasks, so they're off when every target is done,
        // as Task ▸'s items are.
        let plans = workbench.canPlan(tasks)
        Button("Plan for Today", systemImage: "calendar.badge.clock") { workbench.plan(ids) }
            .disabled(!plans)
        Button("Find a Slot", systemImage: "sparkles") { workbench.fit(ids) }
            .disabled(!plans)
        if let details { details.planning }
        // The one flag toggles, so it reads every target as Task ▸ does: all flagged unflags them.
        let unflags = !tasks.isEmpty && tasks.allSatisfy(\.isFlagged)
        Button(unflags ? "Unflag" : "Flag", systemImage: unflags ? "flag.slash" : "flag") { workbench.star(ids) }
        // The palette's subdirectory_arrow_right.
        Menu("Move To", systemImage: "arrow.turn.down.right") {
            ForEach(library.lists, id: \.id) { list in
                NXListMenuButton(list: list) { workbench.move(ids, to: list.id) }
            }
        }
        Divider()
        if ids.count == 1 {
            if details == nil {
                Button("Open Details", systemImage: "sidebar.right") {
                    showMain?()
                    workbench.inspect(ids[0])
                }
            }
            // Written in the details, never in the row.
            Button(tasks.first?.note.isEmpty == false ? "Edit Note" : "Add Note", systemImage: "text.alignleft") {
                if let details {
                    details.writeNote()
                } else {
                    showMain?()
                    workbench.writeNote(ids[0])
                }
            }
            // Off where work can't start, a done task included, as Task ▸'s is.
            Button("Start Focus", systemImage: "play") {
                showMain?()
                workbench.openFocus(on: ids[0])
            }
                .disabled(tasks.first.flatMap { env.calendar.validWorkTask(WorkTaskReference($0)) } == nil)
            CopyItemLinkButton(target: .task(ids[0]), iconed: true)
            Button("Copy Text", systemImage: "doc.on.clipboard") { workbench.copyText(ids[0]) }
            Button("Copy Content and Subtasks", systemImage: "list.bullet.clipboard") { workbench.copyContent(ids[0]) }
            Divider()
            Button("Duplicate", systemImage: "plus.square.on.square") {
                showMain?()
                workbench.duplicate(ids[0])
            }
            Button("Use as Template…", systemImage: "doc.on.doc") {
                showMain?()
                env.templateCopyRequest = TemplateCopyRequest(source: .task(ids[0]))
            }
        }
        Divider()
        Button("Move to Trash", systemImage: "trash", role: .destructive) { workbench.trash(ids) }
    }
}
