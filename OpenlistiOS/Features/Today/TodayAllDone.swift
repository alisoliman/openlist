//
//  TodayAllDone.swift
//  OpenlistiOS
//

import SwiftUI

/// Today with everything on it done (`PhoneAllDone`): the full ink ring,
/// "All done", what tomorrow holds ("Tomorrow has 4 tasks.", no line when it
/// holds nothing) and Look at tomorrow, which opens Calendar on tomorrow's
/// hours. Arriving as the last task finishes, the ring fills from where the
/// day stood and the words rise in under it; opened on a day already done,
/// it's simply full. Reduce Motion cross-fades.
struct TodayAllDone: View {
    /// Done today, which the ring filled with.
    let doneCount: Int
    let tomorrowCount: Int
    /// The last task has just finished here: the ring fills, rather than
    /// showing full.
    let fills: Bool
    let lookAtTomorrow: () -> Void
    @Environment(\.olStyle) private var style
    @State private var shown = false

    var body: some View {
        let rises = fills && !style.reduceMotion
        VStack(spacing: 0) {
            OLProgressGlyph(progress: 1, drawsIn: fills && !style.reduceMotion,
                            drawsFrom: doneCount > 0 ? Double(doneCount - 1) / Double(doneCount) : 0, line: 4)
                .foregroundStyle(OL.ink)
                .frame(width: 96, height: 96)
            VStack(spacing: 0) {
                Text("All done")
                    .font(.title2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .tracking(-0.22)
                    .foregroundStyle(OL.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 22)
                if let line = Self.tomorrowLine(tomorrowCount) {
                    Text(line)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(OL.muted)
                        .contentTransition(.numericText(value: Double(tomorrowCount)))
                        .padding(.top, 6)
                        .accessibilityIdentifier("today.tomorrow")
                }
                Button("Look at tomorrow", action: lookAtTomorrow)
                    .buttonStyle(.olPill(.well, font: .subheadline.weight(.medium)))
                    .padding(.top, 18)
                    .accessibilityHint("Opens tomorrow in Calendar.")
                    .accessibilityIdentifier("today.lookAtTomorrow")
            }
            .multilineTextAlignment(.center)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || !rises ? 0 : 10)
        }
        .frame(maxWidth: .infinity)
        // Clear of what's above and below it, when the words fill the page.
        .padding(.vertical, 16)
        .padding(.horizontal, OLMetrics.contentInset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.allDone")
        .onAppear {
            guard !shown else { return }
            guard fills else {
                shown = true
                return
            }
            // The words come once the ring has nearly filled.
            withAnimation(style.fading(OLStyle.smooth.delay(style.reduceMotion ? 0 : 0.3))) { shown = true }
        }
    }

    /// Done today's fold under it, which the room it's centred in leaves out.
    static let foldRoom: CGFloat = 50

    /// "Tomorrow has 4 tasks.", "Tomorrow has 1 task.", or no line.
    static func tomorrowLine(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "Tomorrow has 1 task." : "Tomorrow has \(count) tasks."
    }
}
