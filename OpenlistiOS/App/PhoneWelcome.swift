import SwiftUI

/// A one-page introduction. The checkmark is the one used on tasks, but
/// the example lives only in this view. Neither exit writes a task.
struct PhoneWelcome: View {
    let finish: (_ addTask: Bool) -> Void
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var type
    @State private var checked = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                PaperIllustration(scene: .welcome(checked: checked))
                    .frame(maxWidth: type.isAccessibilitySize ? 158 : 266)
                    .padding(.bottom, 18)
                Text("Welcome to Openlist")
                    .font(.system(.largeTitle, weight: .bold))
                    .tracking(-0.85)
                    .foregroundStyle(OL.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Plan one day at a time. Save everything else in Inbox for later.")
                    .font(.body)
                    .foregroundStyle(OL.muted)
                    .lineSpacing(3)
                    .frame(maxWidth: 330)
                    .padding(.top, 12)
                example
                    .padding(.top, 34)
                actions
                    .padding(.top, 40)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 390)
            .padding(.horizontal, OLMetrics.gutter + OLMetrics.contentInset)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .background(OLGround().ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.welcome")
    }

    private var example: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(style.fading(OLStyle.snappy)) { checked.toggle() }
            } label: {
                HStack(spacing: 14) {
                    OLCheckmark(state: checked ? .done : .open, size: 26)
                    Text("Take a deep breath")
                        .font(.body.weight(.medium))
                        .strikethrough(checked)
                        .foregroundStyle(checked ? OL.muted : OL.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .olCard()
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .olHaptic(.completed, trigger: checked) { _, completed in completed }
            .accessibilityIdentifier("welcome.practice")
            .accessibilityLabel("Example task, take a deep breath")
            .accessibilityValue(checked ? "Completed" : "Open")
            .accessibilityHint(checked ? "Reopens the example." : "Completes the example.")
            Text(checked ? "Done. Tap again to undo." : "Tap the circle to finish this example.")
                .font(OLFont.note)
                .foregroundStyle(OL.muted)
                .contentTransition(.opacity)
                .accessibilityHidden(true)
        }
    }

    private var actions: some View {
        VStack(spacing: 6) {
            Button("Add your first task") { finish(true) }
                .buttonStyle(.olPill(.ink, height: 54, block: true, font: OLFont.buttonLarge))
                .accessibilityHint("Opens a new task for today.")
                .accessibilityIdentifier("welcome.add")
                .keyboardShortcut(.defaultAction)
            Button("Skip to Today") { finish(false) }
                .buttonStyle(.olLink())
                .accessibilityIdentifier("welcome.start")
                .keyboardShortcut(.cancelAction)
        }
    }
}
