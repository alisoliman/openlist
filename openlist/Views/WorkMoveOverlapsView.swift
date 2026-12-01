import SwiftUI

/// What a move of planned work would overlap, each with its time.
struct WorkMoveOverlapsView: View {
    let overlaps: [WorkMoveOverlap]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(overlaps) { overlap in
                VStack(alignment: .leading, spacing: 3) {
                    Text(overlap.title).font(.system(size: NXType.body, weight: .medium)).foregroundStyle(NX.ink)
                    Text("\(NXFormat.dueLabel(overlap.start)) \(NXFormat.clock(overlap.start))–\(NXFormat.clock(overlap.end))")
                        .font(.system(size: NXType.caption)).foregroundStyle(NX.textTertiary)
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
