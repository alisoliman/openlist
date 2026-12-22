import SwiftData
import SwiftUI

/// One scheduling surface; switching sections never dismisses the popover or
/// commits an untouched control. Edits go through the workbench, as the
/// details' chips do. Like the design's cards, it fits what it shows, up
/// to a height past which the section scrolls.
struct TaskSchedulePicker: View {
    let block: Block
    @State private var section: DetailPicker
    /// The section's height as last laid out; nil until it first is.
    @State private var contentHeight: CGFloat?
    /// What's staged and not yet set, which Done and a click away set first:
    /// a due phrase or time typed, or the reminder's day and time picked.
    @State private var typedValue: NXPendingCustomValue?
    private static let maximumHeight: CGFloat = 510
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.dismiss) private var dismiss

    init(block: Block, initialSection: DetailPicker = .due) {
        self.block = block
        _section = State(initialValue: Self.opening(initialSection, for: block))
    }

    /// The section it opens on: Due for Labels, which it doesn't hold, and
    /// Repeat for a done task's Due, which can't be changed.
    static func opening(_ section: DetailPicker, for block: Block) -> DetailPicker {
        let section = section == .labels ? .due : section
        return section == .due && dueRefusal(for: block) != nil ? .repeatRule : section
    }

    /// Why Due can't be changed here, or nil: a done task has no date to
    /// change, as the date panel, which refuses one, says.
    static func dueRefusal(for block: Block) -> String? {
        Workbench.isSchedulable(block) ? nil : Workbench.doneTaskSchedule
    }

    var body: some View {
        // SwiftUI may update this child after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { liveContent }
    }

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Schedule")
                        .font(.system(size: NXType.body, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(block.displayTitle)
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Done", action: done)
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary, size: .small))
            }

            // The schedule's words, in their order.
            let refusal = Self.dueRefusal(for: block)
            // Its own tabs, to VoiceOver too: each says whether it's the one
            // on show, and Due, off for a done task, says why.
            NXSegmented(options: [(DetailPicker.due, "Due"), (.repeatRule, "Repeat"), (.reminder, "Reminder")],
                        selection: section, disabled: refusal.map { [.due: $0] } ?? [:]) { section = $0 }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Schedule section")
                // Done while Due is on show: it moves to Repeat.
                .onChange(of: refusal != nil) { _, refused in
                    if refused, section == .due { section = .repeatRule }
                }

            ScrollView {
                Group {
                    switch section {
                    case .due, .labels:
                        if let refusal {
                            // Done while it was open: what Due would hold, said.
                            Text(refusal)
                                .font(.system(size: NXType.body))
                                .foregroundStyle(NX.textTertiary)
                        } else {
                            DueDatePicker(block: block)
                        }
                    case .reminder: ReminderPicker(block: block)
                    case .repeatRule: RecurrencePicker(block: block)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                    // The first height lands as it is; a new section, or one
                    // that grows or shrinks, eases to its own.
                    if contentHeight == nil { contentHeight = height }
                    else { withAnimation(style.ease(200)) { contentHeight = height } }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(contentHeight ?? Self.maximumHeight, Self.maximumHeight))
        }
        .padding(16)
        .frame(width: 350)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
        .environment(\.calendar, env.settings.calendar)
        .onPreferenceChange(NXPendingCustomValueKey.self) { typedValue = $0 }
        // A click away keeps what was staged, as Done does, with no Cancel
        // to have asked for it to go.
        .onDisappear { _ = typedValue?.commit() }
    }

    /// Closing while something is staged keeps it, as leaving its field
    /// does, where closing the popover may not get to it. Done beeps, and
    /// stays, on what can't be set: text that isn't a date or a time, or a
    /// reminder time that has passed.
    private func done() {
        if let typedValue {
            guard typedValue.commit() else { NSSound.beep(); return }
            self.typedValue = nil
        }
        dismiss()
    }
}

/// The schedule pickers' small toggle pills: a darker grey and ink words
/// when on, faint grey when off. As the design's, they have no hover; only choosing one
/// changes its fill.
struct NXPickerPill<Label: View>: View {
    @Environment(\.nextStyle) private var style
    let isOn: Bool
    var padding = EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8)
    /// The label's line box, 12/1: the label is this tall, and text or a
    /// symbol running taller overflows it evenly, as CSS lays out line-height 1.
    /// A fixed box, not half-leading, as SF Symbols stand taller than the
    /// design's icons.
    var line: CGFloat = NXType.callout
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: NXType.callout, weight: .medium))
                .lineLimit(1)
                .frame(height: line)
                .padding(padding)
                .modifier(NXPickerPillFade(isOn: isOn, on: (style.chosenText, style.chosenFill),
                                              off: (NX.textSecondary, NX.ink(0.05))))
                .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
    }
}

/// The design's pill `transition: background 140ms ease, color 140ms ease`:
/// the text's and the fill's colours fade, while the label, and the width it
/// takes, change at once, as CSS moves neither. The colours follow in a step
/// of their own, since an animation scoped to them wouldn't reach the text.
private struct NXPickerPillFade: ViewModifier {
    let isOn: Bool
    let on: (text: Color, fill: Color)
    let off: (text: Color, fill: Color)
    /// The colours shown, `isOn`'s once it has changed.
    @State private var shown: Bool

    init(isOn: Bool, on: (text: Color, fill: Color), off: (text: Color, fill: Color)) {
        self.isOn = isOn
        self.on = on
        self.off = off
        _shown = State(initialValue: isOn)
    }

    func body(content: Content) -> some View {
        let colors = shown ? on : off
        content
            .foregroundStyle(colors.text)
            .background(colors.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onChange(of: isOn) { _, now in withAnimation(NX.ease(140)) { shown = now } }
    }
}
