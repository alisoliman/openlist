//
//  OLDetailParts.swift
//  OpenlistiOS
//

import SwiftUI

// Task detail's and its history's parts (session D of the ios-taste pass),
// kept here until they're promoted beside the foundation's components.

// MARK: - Timeline

/// One change on a thing's timeline (Calendar's time as space, turned on
/// its side): a node on a vertical rule, its glyph saying what kind of
/// change, then a sentence, its detail and the time. The rule runs on
/// down to the next node unless this is the last.
///
/// At the accessibility text sizes the time goes under the sentence, rather
/// than hold a column at the end that leaves the words too narrow and breaks
/// them mid-word, and the node stops growing at 44 pt, giving the words its room.
struct OLTimelineNode: View {
    let symbol: String
    var tint: Color
    let text: String
    var detail: String?
    let time: String
    var isFirst = false
    var isLast = false
    @ScaledMetric(relativeTo: .footnote) private var scaledNode: CGFloat = 30
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var node: CGFloat { min(scaledNode, 44) }

    init(symbol: String, tint: Color = OL.muted, text: String, detail: String? = nil, time: String,
         isFirst: Bool = false, isLast: Bool = false) {
        self.symbol = symbol
        self.tint = tint
        self.text = text
        self.detail = detail
        self.time = time
        self.isFirst = isFirst
        self.isLast = isLast
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: node * 0.42, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: node, height: node)
                .background(OL.sunken, in: .circle)
                .padding(.top, 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if dynamicTypeSize.isAccessibilitySize {
                    sentence
                    timeText
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        sentence
                        timeText
                    }
                }
                if let detail, !detail.isEmpty {
                    Text(detail).font(OLFont.meta).foregroundStyle(OL.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
        }
        .background(alignment: .topLeading) {
            // The rule, from the node above through this one to the next.
            VStack(spacing: 0) {
                Rectangle().fill(isFirst ? .clear : OL.line).frame(width: 2, height: 8)
                Color.clear.frame(width: 2, height: node)
                Rectangle().fill(isLast ? .clear : OL.line).frame(width: 2)
            }
            .frame(width: node)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var sentence: some View {
        Text(text)
            .font(OLFont.note.weight(.medium))
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timeText: some View {
        Text(time)
            .font(OLFont.trailing)
            .foregroundStyle(OL.muted)
    }
}
