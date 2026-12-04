//
//  SelectMode.swift
//  OpenlistiOS
//

import SwiftUI

/// Select many (mockup 11): a mode of a list's page, its open tasks in one
/// run to pick from, subtasks indented under their task as on the page,
/// under a large count of those picked, and the bulk bar in
/// the dock's place with the design DNA's hierarchy: Mark done the one
/// filled action, Move to today, to tomorrow and to another list as glyphs
/// named under them, as the dock's tabs are, and Move to Trash last, set
/// apart by a rule. Each is one step with Undo in the tray, and ends the mode.
struct SelectMode: ViewModifier {
    @Binding var isSelecting: Bool
    let listTitle: String
    /// The page's open tasks, in its order.
    let tasks: [Block]
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.olDockDrop) private var dockDrop
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 52
    @State private var token = UUID()
    @State private var selection: Set<UUID> = []
    @State private var picksList = false

    func body(content: Content) -> some View {
        content
            // The page under the mode is out of reach while it's up.
            .accessibilityHidden(isSelecting)
            .overlay {
                if isSelecting {
                    page
                        .transition(style.reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(style.fading(.snappy(duration: 0.3)), value: isSelecting)
            .onChange(of: isSelecting, initial: true) { _, selecting in
                env.navigator.hidesDock(selecting, for: token)
                SwipeBack.suspend(selecting, for: token)
                if !selecting { selection = [] }
            }
            .onChange(of: env.navigator.arrivals) { isSelecting = false }
            .onDisappear {
                env.navigator.hidesDock(false, for: token)
                SwipeBack.suspend(false, for: token)
            }
    }

    private var page: some View {
        let picked = tasks.filter { selection.contains($0.id) }
        let allPicked = !tasks.isEmpty && picked.count == tasks.count
        return OLScreen(identifier: "screen.select", escape: { isSelecting = false }) {
            OLTopBar {
                Button(allPicked ? "Select none" : "Select all") {
                    selection = allPicked ? [] : Set(tasks.map(\.id))
                }
                .buttonStyle(.olLink())
                .accessibilityIdentifier("select.all")
            } trailing: {
                Button("Done") { isSelecting = false }
                    .buttonStyle(.olLink(strong: true))
                    .accessibilityIdentifier("select.done")
            }
        } content: {
            count(picked.count)
            if !tasks.isEmpty {
                // Subtasks stay under their task, indented as on the page.
                let depths = Self.depths(of: tasks) { env.store.block(id: $0) }
                OLCardRows(tasks, lazy: true, depth: { depths[$0.id] ?? 0 }) { task, separator in
                    row(task, depth: depths[task.id] ?? 0, separator: separator)
                }
                .padding(.top, OLMetrics.headerGap)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SelectBar(
                primary: .init(symbol: "checkmark", label: "Mark done", isEnabled: !picked.isEmpty) {
                    finish { env.actions.complete(picked) }
                },
                moves: [
                    .init(symbol: "sun.max", caption: "Today", label: "Move to today", isEnabled: !picked.isEmpty) {
                        finish { env.actions.schedule(picked, on: PhoneDay.today.date(now: env.now, calendar: env.settings.calendar)) }
                    },
                    .init(symbol: "arrow.right", caption: "Tomorrow", label: "Move to tomorrow", isEnabled: !picked.isEmpty) {
                        finish { env.actions.schedule(picked, on: PhoneDay.tomorrow.date(now: env.now, calendar: env.settings.calendar)) }
                    },
                    .init(symbol: "square.grid.2x2", caption: "Move", label: "Move to another list", isEnabled: !picked.isEmpty) {
                        picksList = true
                    },
                ],
                destructive: .init(symbol: "trash", caption: "Trash", label: "Move to Trash", isEnabled: !picked.isEmpty) {
                    finish { env.actions.trash(picked) }
                })
            // In the dock's place.
            .offset(y: dockDrop)
        }
        .sheet(isPresented: $picksList) {
            // Every list but the one they're all in already, found by name.
            let shared = Set(picked.map(\.listID))
            ListPickerSheet(title: "Move \(picked.count == 1 ? "1 task" : "\(picked.count) tasks") to",
                            excluding: shared.count == 1 ? Set(shared.compactMap(\.self)) : []) { list in
                finish { env.actions.move(picked, to: list) }
            }
        }
    }

    /// How many are picked, as the page's figure: "3 selected", the number
    /// at display size in the brand's words, the list and its open count
    /// whispering under it.
    private func count(_ picked: Int) -> some View {
        let figure = Text("\(picked)")
            .font(OLFont.hero(size: min(countSize, 80)))
            .foregroundStyle(OL.accentText)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(figure) selected")
                .font(OLFont.statSmall)
                .foregroundStyle(OL.ink)
                .contentTransition(.numericText(value: Double(picked)))
                .animation(style.animation(.snappy(duration: 0.25)), value: picked)
                .accessibilityAddTraits(.isHeader)
            Text("of \(tasks.count) open in \(listTitle)")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    /// How deep each task sits among the ones to pick: the tasks above it
    /// that are on show, each a step in, whatever holds them on the page
    /// (a heading, a text line). A subtask whose task isn't open to pick
    /// steps out to the level of the nearest one that is, so no row looks to
    /// belong to the unrelated task above it.
    static func depths(of tasks: [Block], parent: (UUID) -> Block?) -> [UUID: Int] {
        let shown = Set(tasks.map(\.id))
        var depths: [UUID: Int] = [:]
        for task in tasks {
            var depth = 0
            var seen: Set<UUID> = [task.id]
            var next = task.parentID
            while let id = next, seen.insert(id).inserted, let ancestor = parent(id) {
                if shown.contains(id) { depth += 1 }
                next = ancestor.parentID
            }
            depths[task.id] = depth
        }
        return depths
    }

    private func row(_ task: Block, depth: Int, separator: OLSeparator) -> some View {
        let isOn = selection.contains(task.id)
        // The page's own chips, picked or not: its date, a repeat, a star.
        let trailing = PhoneTaskRow.trailing(for: task, context: .list, showsStar: false,
                                             now: env.now, calendar: env.settings.calendar)
        let toggle = {
            if isOn { selection.remove(task.id) } else { selection.insert(task.id) }
        }
        // The checkbox and the rest of the row both pick it.
        return OLTaskChipRow(title: task.displayTitle, state: isOn ? .selected : .open, priority: task.priority,
                             starred: task.isStarred, depth: depth, trailing: trailing, separator: separator, onToggle: toggle, onOpen: toggle)
            .background(isOn ? Self.pickedWash : .clear)
            .olFeedback(.selection, trigger: isOn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(task.displayTitle)
            .accessibilityValue(trailing.map { $0.accessibilityLabel ?? $0.text ?? "" } ?? "")
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { toggle() }
            .accessibilityIdentifier("select.row")
    }

    private func finish(_ action: () -> Void) {
        action()
        isSelecting = false
    }

    /// A picked row's wash: the honey (the dark accent text) over the row's
    /// card, 20% in light and 18% in dark. Lighter than the chips' well and
    /// the hairlines in light, where the soft accent is that well and would
    /// hide them; a clear step up from the card in dark, where the soft
    /// accent nearly is the card. The filled checkbox says it's picked;
    /// the wash only shows the run.
    private static let pickedWash = OLColorPair(light: 0xEEEEF3, dark: 0x444446).color
}

/// Select's actions in the dock's place, with the design DNA's hierarchy:
/// the one primary (Mark done) as a filled honey capsule with its words,
/// the moves as white glyphs each named under it, as the dock's tabs are,
/// and the destructive one last, set apart by a rule rather than by red. On
/// the `floatingBar` slab, 64 high. The names keep the dock's size at every text
/// size, with the Large Content Viewer for more; where the row can't hold
/// Mark done's words beside them (the accessibility sizes, a narrow
/// window), Mark done takes a line of its own above them.
private struct SelectBar: View {
    struct Action: Identifiable {
        let symbol: String
        /// The word under the glyph: "Tomorrow".
        var caption: String?
        /// What it does, which VoiceOver hears: "Move to tomorrow".
        let label: String
        var isEnabled = true
        let perform: () -> Void
        var id: String { label }

        init(symbol: String, caption: String? = nil, label: String, isEnabled: Bool = true,
             perform: @escaping () -> Void) {
            self.symbol = symbol
            self.caption = caption
            self.label = label
            self.isEnabled = isEnabled
            self.perform = perform
        }
    }

    let primary: Action
    let moves: [Action]
    let destructive: Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                primaryButton(block: false)
                    .padding(.trailing, 2)
                glyphs
            }
            .padding(.horizontal, 10)
            .frame(height: OLMetrics.dockHeight)
            .background { Capsule(style: .continuous).fill(OL.floatingBar).olShadow(.float) }
            VStack(spacing: 6) {
                primaryButton(block: true)
                HStack(spacing: 2) { glyphs }
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: OLMetrics.dockHeight / 2, style: .continuous).fill(OL.floatingBar).olShadow(.float)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, OLMetrics.gutter)
        .frame(maxWidth: OLMetrics.paperWidth)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for selected tasks")
    }

    private func primaryButton(block: Bool) -> some View {
        Button(action: primary.perform) {
            Label(primary.label, systemImage: primary.symbol)
                .font(OLFont.buttonSmall)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .foregroundStyle(primary.isEnabled ? OL.onAccent : OL.onTray.opacity(0.7))
                .padding(.horizontal, 16)
                .frame(maxWidth: block ? .infinity : nil, minHeight: 44)
                .background(primary.isEnabled ? OL.accent : OL.onTray.opacity(0.14), in: .capsule)
                .contentShape(.capsule)
                .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLPressStyle(hover: .lift))
        .disabled(!primary.isEnabled)
        .fixedSize(horizontal: !block, vertical: false)
        .accessibilityShowsLargeContentViewer()
    }

    @ViewBuilder private var glyphs: some View {
        ForEach(moves) { glyph($0) }
        Rectangle()
            .fill(OL.onTray.opacity(0.28))
            .frame(width: 1, height: 28)
            .padding(.horizontal, 2)
            .accessibilityHidden(true)
        glyph(destructive)
    }

    /// A glyph over its one-word name, as the dock draws a tab: 20 pt
    /// symbols and 11 pt words that keep their size at every text size.
    private func glyph(_ action: Action) -> some View {
        Button(action: action.perform) {
            VStack(spacing: 3) {
                Image(systemName: action.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                if let caption = action.caption {
                    // Whole, its column as wide as it needs: the others
                    // share what's left, each still a 44 pt target.
                    Text(caption)
                        .font(OLFont.tabLabel)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .dynamicTypeSize(.large)
            .foregroundStyle(OL.onTray)
            .padding(.horizontal, 2)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 52)
            .contentShape(.rect)
        }
        // Disabled, the press style dims it.
        .buttonStyle(OLPressStyle())
        .disabled(!action.isEnabled)
        .accessibilityLabel(action.label)
        .accessibilityShowsLargeContentViewer {
            Label(action.label, systemImage: action.symbol)
        }
    }
}
