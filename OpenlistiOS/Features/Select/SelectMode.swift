//
//  SelectMode.swift
//  OpenlistiOS
//

import SwiftUI

/// Select many (mockup 11): a mode of a list's page, its open tasks in one
/// run to pick from under a large count of those picked, and the bulk bar in
/// the dock's place with the design DNA's hierarchy: Mark done the one
/// filled action, Move to today, to tomorrow and to another list as glyphs,
/// and Move to Trash last, set apart by a rule. Each is one step with Undo
/// in the tray, and ends the mode.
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
                OLCardRows(tasks, lazy: true) { task, separator in
                    row(task, separator: separator)
                }
                .padding(.top, OLMetrics.headerGap)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            OLSelectBar(
                primary: .init(symbol: "checkmark", label: "Mark done", isEnabled: !picked.isEmpty) {
                    finish { env.actions.complete(picked) }
                },
                moves: [
                    .init(symbol: "sun.max", label: "Move to today", isEnabled: !picked.isEmpty) {
                        finish { env.actions.schedule(picked, on: PhoneDay.today.date(now: env.now, calendar: env.settings.calendar)) }
                    },
                    .init(symbol: "arrow.right", label: "Move to tomorrow", isEnabled: !picked.isEmpty) {
                        finish { env.actions.schedule(picked, on: PhoneDay.tomorrow.date(now: env.now, calendar: env.settings.calendar)) }
                    },
                    .init(symbol: "square.grid.2x2", label: "Move to another list", isEnabled: !picked.isEmpty) { picksList = true },
                ],
                destructive: .init(symbol: "trash", label: "Move to Trash", isEnabled: !picked.isEmpty) {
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

    private func row(_ task: Block, separator: OLSeparator) -> some View {
        let isOn = selection.contains(task.id)
        let trailing = PhoneTaskRow.trailing(for: task, context: .select, now: env.now, calendar: env.settings.calendar)
        let toggle = {
            if isOn { selection.remove(task.id) } else { selection.insert(task.id) }
        }
        // The checkbox and the rest of the row both pick it.
        return OLTaskChipRow(title: task.displayTitle, state: isOn ? .selected : .open, priority: task.priority,
                             trailing: trailing, separator: separator, onToggle: toggle, onOpen: toggle)
            .background(isOn ? OL.accentSoft : .clear)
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
}
