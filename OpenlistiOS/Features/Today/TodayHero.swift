//
//  TodayHero.swift
//  OpenlistiOS
//

import SwiftUI

/// Today's hero (docs/design/ios-taste/A.md): the day's progress as the
/// ring, the count done at display size in it, and beside it the day and
/// what's left in a few words. The screen's one progress signal. At
/// accessibility sizes the words go under the ring.
struct TodayHero: View {
    let day: Date
    let done: Int
    let total: Int
    let overdue: Int
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.olStyle) private var style

    /// Every task of the day done: "All done" gets its tick, with a success
    /// tap, the day's one celebration.
    private var isComplete: Bool { total > 0 && done >= total }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 22))
        layout {
            // Capped lower than the clear day's ring: at the largest text
            // sizes the Now card still starts on the first screen.
            TodayRing(done: done, total: total, maxSize: 180)
            words
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .olFeedback(.success, trigger: isComplete) { _, complete in complete }
    }

    private var words: some View {
        let left = max(0, total - done)
        return VStack(alignment: .leading, spacing: 6) {
            Text(OLFormat.eyebrowDate(day, calendar: env.settings.calendar))
                .font(OLFont.eyebrow)
                .foregroundStyle(OL.muted)
            HStack(spacing: 6) {
                if isComplete {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(OL.successText)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
                Text(left == 0 ? "All done" : "\(left) to go")
                    .foregroundStyle(OL.ink)
                    .contentTransition(.numericText(value: Double(left)))
            }
            .font(.title3.weight(.semibold))
            if overdue > 0 {
                Label("\(overdue) overdue", systemImage: "exclamationmark.circle.fill")
                    .font(OLFont.meta.weight(.semibold))
                    .foregroundStyle(OL.danger)
                    .labelStyle(OLTightLabel())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        // What's left rolls as tasks are ticked, and the tick springs in;
        // the ring animates its own arc.
        .animation(style.animation(OLStyle.progress), value: done)
        .animation(style.fading(.snappy(duration: 0.3)), value: isComplete)
        .accessibilityElement(children: .combine)
    }
}

/// The ring with its VoiceOver reading and the identifier tests find it by:
/// "Today's progress, 2 of 13 done".
struct TodayRing: View {
    let done: Int
    let total: Int
    var caption: String?
    var symbol: String?
    var size: CGFloat = 140
    var maxSize: CGFloat = 220

    var body: some View {
        OLDayRing(done: done, total: total, symbol: symbol, caption: caption, size: size, maxSize: maxSize)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Today’s progress")
            .accessibilityValue("\(done) of \(total) done")
            .accessibilityIdentifier("today.progress")
    }
}

/// Today with nothing left: the screen becomes the finished day. The full
/// ring holds the count done, "Today is clear" in the serif under it, then
/// the day's other numbers (the streak, the time focused) as figures, and a
/// look at tomorrow. A day that had nothing on it shows the empty ring with
/// the sun in it instead.
struct TodayClear: View {
    let done: Int
    let streak: Int
    /// Minutes of work recorded today.
    let focused: Int
    let action: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            TodayRing(done: done, total: done, caption: "done", symbol: "sun.max", size: 168, maxSize: 240)
            VStack(spacing: 6) {
                OLTitle("Today is clear", size: 28, lineHeight: 32, style: .title)
                Text("Nothing is overdue, due, planned or starred.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 300)
            if streak > 0 || focused > 0 {
                figures
            }
            Button("Look at tomorrow", action: action)
                .buttonStyle(.olOutline())
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private var figures: some View {
        HStack(spacing: 0) {
            if streak > 0 {
                OLDayFigure(text: streak.formatted(), value: Double(streak), unit: streak == 1 ? "day" : "days",
                            label: "Streak")
            }
            if streak > 0, focused > 0 {
                Rectangle().fill(OL.line).frame(width: 1).padding(.vertical, 6).accessibilityHidden(true)
            }
            if focused > 0 {
                if focused < 60 {
                    OLDayFigure(text: focused.formatted(), value: Double(focused), unit: "min", label: "Focused today")
                } else {
                    OLDayFigure(text: OLFormat.span(focused), value: Double(focused), label: "Focused today")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .olCard()
    }
}

/// Today before there's a single task: the day's structure with nothing in
/// it (the DNA's empty states). The empty ring beside the date, then ghost
/// rows where the day's cards will be, and Add a task.
struct TodaySkeleton: View {
    let day: Date
    let add: () -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: OLMetrics.headerGap) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 22))
            layout {
                TodayRing(done: 0, total: 0)
                Text(OLFormat.eyebrowDate(day, calendar: env.settings.calendar))
                    .font(OLFont.eyebrow)
                    .foregroundStyle(OL.muted)
            }
            OLSkeletonState(.rows(3), title: "No tasks yet",
                            message: "What’s due, planned or starred today gathers here.",
                            actionTitle: "Add a task", action: add)
        }
    }
}
