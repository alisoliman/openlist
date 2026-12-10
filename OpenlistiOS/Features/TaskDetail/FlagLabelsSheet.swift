//
//  FlagLabelsSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// Flag and labels (`PhoneLabels`): the Flagged switch, on a red wash while
/// the task is flagged and a neutral well when not (the system switch, red
/// when on), every label as a chip, the task's own in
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
    @FocusState private var naming: Bool

    var body: some View {
        let flagged = task.isFlagged
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                OLSheetTitle("Flag and labels")
                    .padding(.top, 28)
                flagRow(flagged: flagged)
                    .padding(.top, 16)
                OLSheetLabel("Labels")
                    .padding(.top, 20)
                OLFlowLayout {
                    ForEach(library.labels) { label in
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

    /// The flag: its glyph, "Flagged" and the system switch, red when on,
    /// the whole row on the deadline red's wash while flagged and a neutral
    /// well when not; the two cross-fade. The flag bounces as it turns on.
    /// The row is the one thing to tap: the switch only shows it.
    private func flagRow(flagged: Bool) -> some View {
        let binding = Binding(get: { task.isFlagged }, set: { env.actions.setFlagged($0, for: [task]) })
        return Button { binding.wrappedValue.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: "flag")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(flagged ? OL.danger : OL.icon)
                    .symbolEffect(.bounce, value: flagged)
                    .frame(width: 22)
                Text("Flagged")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Flagged", isOn: binding)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(OL.danger)
                    // Drawn, not tapped: a tap anywhere on the row is the row's.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(flagged ? OL.Tint.dangerWash.color : OL.sunken, in: .rect(cornerRadius: 18, style: .continuous))
            .animation(style.fading(OLStyle.snappy), value: flagged)
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(OLPressStyle(scale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flagged")
        .accessibilityValue(flagged ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("labels.flagged")
        .olHaptic(.selection, trigger: flagged)
    }

    /// A label's chip: the task's own in ink with a ✓, the others on a well.
    private func labelChip(_ label: TaskLabel, isOn: Bool) -> some View {
        Button { toggle(label, isOn: isOn) } label: {
            HStack(spacing: 6) {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                Text(label.name)
            }
            .font(.subheadline.weight(isOn ? .semibold : .medium))
            .foregroundStyle(isOn ? OL.onAccent : OL.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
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
        withAnimation(style.fading(OLStyle.snappy)) {
            env.actions.edit([task], text, icon: "tag") { env.store.toggleLabel(id: label.id, on: $0) }
        }
    }

    private func addNew() {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !typed.isEmpty, let label = env.store.findOrCreateLabel(named: typed) else { return }
        name = ""
        if !task.labelIDs.contains(label.id) { toggle(label, isOn: false) }
    }
}
