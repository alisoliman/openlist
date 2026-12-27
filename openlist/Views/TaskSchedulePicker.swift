import SwiftData
import SwiftUI

/// A focused editor for the chosen property. Dates always belong to the
/// date panel, including typed dates with a repeat rule.
struct TaskSchedulePicker: View {
    enum Section: String {
        case repeatRule = "Repeat"
        case reminder = "Reminder"
    }

    let block: Block
    let section: Section
    /// Supplied by the date panel. A details chip presents its own popover.
    var panelHeight: CGFloat?
    /// The section's height as last laid out; nil until it first is.
    @State private var contentHeight: CGFloat?
    /// What's staged and not yet set, which Done and a click away set first:
    /// a custom repeat interval or a reminder day and time.
    @State private var typedValue: NXPendingCustomValue?
    private static let maximumHeight: CGFloat = 510
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // SwiftUI may update this child after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { liveContent }
    }

    private var editorHeight: CGFloat {
        // Leave room for the title, controls and padding in short windows.
        let limit = panelHeight.map { min(Self.maximumHeight, max(120, $0 - 84)) } ?? Self.maximumHeight
        return min(contentHeight ?? (panelHeight == nil ? limit : 280), limit)
    }

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                if panelHeight != nil {
                    Button("Back to Date", systemImage: "chevron.backward") {
                        finish { env.workbench.datePanel?.schedule = nil }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(NXIconButtonStyle(size: 28, radius: 8))
                    .help("Back to Date (Esc)")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.rawValue)
                        .font(.system(size: NXType.body, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(block.displayTitle)
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Done") {
                    finish {
                        if panelHeight != nil { env.workbench.closeDatePanel() }
                        else { dismiss() }
                    }
                }
                .buttonStyle(NXPanelButtonStyle(kind: .secondary, size: .small))
            }

            ScrollView {
                Group {
                    switch section {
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
            .frame(height: editorHeight)
        }
        .padding(16)
        .frame(width: panelHeight == nil ? 350 : nil)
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
    /// stays, on what can't be set: an invalid custom value or a reminder
    /// time that has passed.
    private func finish(_ close: () -> Void) {
        if let typedValue {
            guard typedValue.commit() else { NSSound.beep(); return }
            self.typedValue = nil
        }
        close()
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
