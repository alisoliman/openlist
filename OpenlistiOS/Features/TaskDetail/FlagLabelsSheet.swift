//
//  FlagLabelsSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// Flag and labels: the Flagged switch, every label as a chip, the task's own in
/// ink with a ✓, and New label to name one more. Each change is one step
/// with Undo in the tray; a name typed and not yet added is added as the
/// sheet goes, however it goes.
struct FlagLabelsSheet: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @State private var name = ""
    @State private var query = ""
    @FocusState private var naming: Bool

    var body: some View {
        let flagged = task.isFlagged
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "#")))
        let labels = needle.isEmpty ? library.labels : library.labels.filter { $0.name.localizedStandardContains(needle) }
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                OLSheetTitle("Flag and labels")
                    .padding(.top, 28)
                flagRow(flagged: flagged)
                    .padding(.top, 16)
                OLSheetLabel("Labels")
                    .padding(.top, 20)
                if library.labels.count > 12 || !query.isEmpty {
                    OLSearchField(text: $query, prompt: "Find a label", label: "Find a label")
                        .padding(.top, 8)
                }
                if !needle.isEmpty && labels.isEmpty {
                    Text("No matching labels")
                        .font(.subheadline)
                        .foregroundStyle(OL.muted)
                        .padding(.top, 12)
                }
                OLFlowLayout {
                    ForEach(labels) { label in
                        labelChip(label, isOn: task.labelIDs.contains(label.id))
                    }
                }
                .padding(.top, 8)
                .animation(style.fading(OLStyle.snappy), value: task.labelIDs)
                .olHaptic(.selection, trigger: task.labelIDs)
                newLabel
                    .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Flag and labels")
        .accessibilityIdentifier("sheet.labels")
        .accessibilityAction(.escape) { dismiss() }
        .onDisappear(perform: addNew)
    }

    /// The row is the one thing to tap: the switch only shows it.
    private func flagRow(flagged: Bool) -> some View {
        let binding = Binding(get: { task.isFlagged }, set: { env.actions.setFlagged($0, for: [task]) })
        return Button { binding.wrappedValue.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: flagged ? "flag.fill" : "flag")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(flagged ? OL.ink : OL.icon)
                    .contentTransition(.opacity)
                    .frame(width: 22)
                Text("Flagged")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OLSwitch("Flagged", isOn: binding)
                    // Drawn, not tapped: a tap anywhere on the row is the row's.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(flagged ? OL.Tint.wellStrong.color : OL.sunken, in: .rect(cornerRadius: 18, style: .continuous))
            .animation(style.fading(OLStyle.snappy), value: flagged)
            .contentShape([.interaction, .hoverEffect], .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(OLPressStyle(scale: 0.98))
        .olHaptic(.selection, trigger: flagged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flagged")
        .accessibilityValue(flagged ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("labels.flagged")
    }

    /// A label's chip: the task's own in ink with a ✓, the others on a well.
    private func labelChip(_ label: TaskLabel, isOn: Bool) -> some View {
        Button { toggle(label, isOn: isOn) } label: {
            // Size both states together so picking a label never reflows
            // the other chips or moves the field below them.
            ZStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .scaleEffect(isOn || style.reduceMotion ? 1 : 0.4)
                    Text(label.name).font(.subheadline.weight(.semibold))
                }
                .opacity(isOn ? 1 : 0)
                Text(label.name)
                    .font(.subheadline.weight(.medium))
                    .opacity(isOn ? 0 : 1)
            }
            .foregroundStyle(isOn ? OL.onAccent : OL.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .frame(minHeight: 44)
            .background(isOn ? OL.accent : OL.sunken, in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("labels.label.\(label.name)")
    }

    private var newLabel: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(OL.muted)
            TextField("New label", text: $name, prompt: Text("New label").foregroundStyle(OL.muted))
                .font(.body)
                .foregroundStyle(OL.ink)
                .textInputAutocapitalization(.never)
                // A label is a name, not a word to correct.
                .autocorrectionDisabled()
                .focused($naming)
                .submitLabel(.done)
                .onSubmit {
                    addNew()
                    naming = true
                }
                .accessibilityIdentifier("labels.new")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(OL.sunken, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { naming = true }
    }

    private func toggle(_ label: TaskLabel, isOn: Bool) {
        let text = isOn ? "Removed #\(label.name) · “\(task.displayTitle)”" : "Added #\(label.name) · “\(task.displayTitle)”"
        _ = withAnimation(style.fading(OLStyle.snappy)) {
            env.actions.edit([task], text, icon: "tag") { env.store.toggleLabel(id: label.id, on: $0) }
        }
    }

    private func addNew() {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !typed.isEmpty, let label = env.store.findOrCreateLabel(named: typed) else { return }
        name = ""
        query = ""
        if !task.labelIDs.contains(label.id) { toggle(label, isOn: false) }
    }
}
