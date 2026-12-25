//
//  PhoneSelectBar.swift
//  OpenlistiOS
//

import SwiftUI

/// What can be done to a page's selection (`PhoneSelect`), in the dock's
/// place: a glass capsule of five 48 pt glyphs, Complete all, Change date
/// (the date sheet for them all), Move to list, Flag and Move to Trash in
/// red. Each acts on every task picked and ends the selection; Change date
/// ends it once a date is set.
struct PhoneSelectBar: View {
    @Environment(PhoneEnvironment.self) private var env
    @State private var picksList = false
    /// Trash's warning, played as it goes.
    @State private var trashed = 0

    var body: some View {
        let selection = env.selection
        let covered = picksList || env.navigator.dateSheet?.fromSelection == true
        let tasks = selection.ids.compactMap { env.store.block(id: $0) }.filter { $0.isTask && $0.trashID == nil }
        let open = tasks.filter { !$0.isCompleted && !env.actions.isClosing($0.id) }
        let flags = !open.isEmpty && open.allSatisfy(\.isFlagged)
        HStack(spacing: 0) {
            glyph("checkmark", label: "Complete all", enabled: !open.isEmpty) { Self.completeAll(open, env: env) }
            glyph("calendar", label: "Change date", enabled: !open.isEmpty) { Self.changeDate(open, env: env) }
            glyph("folder", label: "Move to list", enabled: !tasks.isEmpty) { picksList = true }
            glyph(flags ? "flag.slash" : "flag", label: flags ? "Unflag" : "Flag", enabled: !open.isEmpty) {
                env.actions.setFlagged(!flags, for: open)
                selection.end()
            }
            glyph("trash", label: "Move to Trash", tint: OL.danger, enabled: !tasks.isEmpty) {
                trashed += 1
                Self.trash(tasks, env: env)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: OLMetrics.dockHeight)
        .background { OLGlassCapsule(fill: OL.Tint.dock, rim: OL.Tint.dockRim) }
        .padding(.horizontal, OLMetrics.gutter)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .olHaptic(.warning, trigger: trashed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection")
        .accessibilityIdentifier("select.bar")
        // Keep the sheet host alive while its picker covers the bar.
        .opacity(covered ? 0 : 1)
        .allowsHitTesting(!covered)
        .accessibilityHidden(covered)
        .sheet(isPresented: $picksList) {
            let shared = Set(tasks.map(\.listID))
            ListPickerSheet(title: "Move \(tasks.count == 1 ? "1 task" : "\(tasks.count) tasks") to",
                            excluding: shared.count == 1 ? Set(shared.compactMap(\.self)) : []) { list in
                Self.move(tasks, to: list, env: env)
            }
        }
    }

    /// Complete all: one task keeps its Undo on its row's countdown; several
    /// get one Undo for them all in the tray.
    static func completeAll(_ open: [Block], env: PhoneEnvironment) {
        env.actions.complete(open, undoOnRow: open.count == 1)
        env.selection.end()
    }

    /// Change date: the date sheet on them all, which ends the selection
    /// once it moves them.
    static func changeDate(_ open: [Block], env: PhoneEnvironment) {
        env.navigator.openDateSheet(open.map(\.id), fromSelection: true)
    }

    static func move(_ tasks: [Block], to list: TaskList, env: PhoneEnvironment) {
        env.actions.move(tasks, to: list)
        env.selection.end()
    }

    static func trash(_ tasks: [Block], env: PhoneEnvironment) {
        env.actions.trash(tasks)
        env.selection.end()
    }

    private func glyph(_ symbol: String, label: String, tint: Color = OL.ink, enabled: Bool,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                // The canvas's own calendar, as the dock's tab draws it.
                if symbol == "calendar" {
                    OLCalendarGlyph().frame(width: 22, height: 22)
                } else {
                    Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                }
            }
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        .buttonStyle(OLPressStyle())
        .disabled(!enabled)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(label)
        .accessibilityIdentifier("select.\(label)")
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

/// A page's bar in selection, over its own (`PhoneSelect`): "3 selected",
/// the count rolling, and Done in a glass capsule.
struct OLSelectionHeader: View {
    let count: Int
    let done: () -> Void
    @Environment(\.olStyle) private var style

    var body: some View {
        HStack(spacing: 8) {
            Text("\(count) selected")
                .font(.headline)
                .foregroundStyle(OL.ink)
                .contentTransition(.numericText(value: Double(count)))
                .animation(style.fading(OLStyle.snappy), value: count)
                .padding(.leading, OLMetrics.contentInset)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("select.count")
            Spacer(minLength: 8)
            Button(action: done) {
                Text("Done")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background { OLGlassCapsule(shadow: nil) }
                    .contentShape([.interaction, .hoverEffect], .capsule)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityIdentifier("select.done")
        }
        .frame(minHeight: 44)
    }
}

/// The selection's hint under a page's rows.
struct OLSelectionHint: View {
    var body: some View {
        Text("Tap other tasks, or drag down the right edge.")
            .font(.footnote)
            .foregroundStyle(OL.muted)
            .padding(.horizontal, OLMetrics.contentInset)
            .padding(.top, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("select.hint")
    }
}
