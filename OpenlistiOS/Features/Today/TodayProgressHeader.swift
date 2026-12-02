import SwiftUI

/// A small completion rail keeps progress visible without competing with tasks.
struct TodayProgressHeader<Actions: View>: View {
    let title: String
    let done: Int
    let total: Int
    @ViewBuilder var actions: Actions
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.olStyle) private var style

    /// Every task of the day done: the rail fills green and the count gets
    /// its tick, with a success tap, the day's one celebration.
    private var isComplete: Bool { total > 0 && done >= total }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OLTopBar {
                OLTitle(title)
                    .padding(.leading, 10)
            } trailing: { actions }
            if total > 0 {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        count
                        rail
                    }
                } else {
                    HStack(spacing: 12) {
                        rail
                        count
                    }
                }
            }
        }
        .padding(.top, 4)
        // The rail fills and the count rolls as tasks are ticked.
        .animation(style.animation(OLStyle.progress), value: done)
        .animation(style.fading(.snappy(duration: 0.3)), value: isComplete)
        .olFeedback(.success, trigger: isComplete) { _, complete in complete }
    }

    private var rail: some View {
        ProgressView(value: Double(done), total: Double(total))
            .tint(isComplete ? OL.success : OL.muted)
            .accessibilityLabel("\(title)’s progress")
            .accessibilityValue("\(done) of \(total) done")
            .accessibilityIdentifier("today.progress")
    }

    private var count: some View {
        HStack(spacing: 4) {
            if isComplete {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(OL.successText)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                    .accessibilityHidden(true)
            }
            Text("\(done) of \(total) done")
                .foregroundStyle(isComplete ? OL.successText : OL.muted)
                .contentTransition(.numericText(value: Double(done)))
        }
        .font(.caption.monospacedDigit())
    }
}
