//
//  OLDetailParts.swift
//  OpenlistiOS
//

import SwiftUI

// Task detail's and its history's parts (session D of the ios-taste pass),
// kept here until they're promoted beside the foundation's components.

// MARK: - Property card

/// One fact about a thing as a small module card (Weather's anatomy: a
/// glyph and a label in small capitals, then the value, large), for a
/// detail page's grid of properties in place of a form's rows. Put it in a
/// `Button` or `Menu` label: it reads as one element, "When, Today, 11:30",
/// and the card takes the whole press.
struct OLPropertyCard<Value: View>: View {
    let title: String
    let symbol: String
    var tint: Color
    /// What a tap does, at the label's end: a menu's ⌃⌄, a sheet's ›.
    var accessory: String?
    @ViewBuilder var value: Value
    @ScaledMetric(relativeTo: .title3) private var minHeight: CGFloat = 84

    init(_ title: String, symbol: String, tint: Color = OL.muted, accessory: String? = "chevron.up.chevron.down",
         @ViewBuilder value: () -> Value) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.accessory = accessory
        self.value = value()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol).imageScale(.small)
                Text(title)
                Spacer(minLength: 0)
                if let accessory {
                    Image(systemName: accessory)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(OL.muted)
                }
            }
            .font(OLFont.unit)
            .foregroundStyle(tint)
            value
                .font(OLFont.propertyValue)
                .foregroundStyle(OL.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .olCard()
        .contentShape(shape)
        .contentShape(.hoverEffect, shape)
        .accessibilityElement(children: .combine)
    }
}

extension OLFont {
    /// 20 semibold: a property card's value, "Today, 11:30–11:50".
    static let propertyValue = Font.title3.weight(.semibold)
    /// 34 bold: a poster's title, the thing the page is (Task detail's task),
    /// the largest words on it.
    static let posterTitle = Font.largeTitle.weight(.bold)
}

/// Two cards side by side at one height, the taller's, 10 pt apart; one
/// over the other at the accessibility text sizes, where half the width
/// can't hold a value.
struct OLCardPair<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: OLMetrics.cardGap) {
                leading
                trailing
            }
        } else {
            HStack(alignment: .top, spacing: OLMetrics.cardGap) {
                leading.frame(maxWidth: .infinity, maxHeight: .infinity)
                trailing.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Poster back button

/// `OLBackButton` for a poster: the same "< Title" and VoiceOver's "Back to
/// …", in ink, as a poster's tones hold ink at 4.5:1 (7:1) but not the
/// brand's honey words.
struct OLPosterBackButton: View {
    let title: String
    let action: () -> Void
    /// The chevron grows with the title beside it.
    @ScaledMetric(relativeTo: .body) private var chevron: CGFloat = 20

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                // Grows with the words, to half again its size, so the
                // title keeps the bar's room at the largest sizes.
                let size = min(chevron, 30)
                Image(systemName: "chevron.left")
                    .font(.system(size: size, weight: .medium))
                    .frame(width: size * 1.1, height: size * 1.1)
                Text(title.count > OLBackButton.longestTitle ? "Back" : title)
                    .lineLimit(1)
            }
            .font(OLFont.link)
            .foregroundStyle(OL.ink)
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Back to \(title)")
    }
}

// MARK: - Priority meter

/// A task's priority as a meter of three rising bars, as many filled as it
/// is urgent, in its checkbox's colour: the count says it without the
/// colour (Differentiate Without Color). Decorative: the words beside it
/// say the priority.
struct OLPriorityMeter: View {
    let priority: TaskPriority
    @ScaledMetric(relativeTo: .title3) private var unit: CGFloat = 4

    init(_ priority: TaskPriority) { self.priority = priority }

    var body: some View {
        HStack(alignment: .bottom, spacing: unit * 0.75) {
            ForEach(1...3, id: \.self) { level in
                RoundedRectangle(cornerRadius: unit * 0.4, style: .continuous)
                    .fill(level <= priority.rawValue ? Self.color(priority) : OL.sunken)
                    .frame(width: unit * 1.25, height: unit * (1.5 + CGFloat(level)))
            }
        }
        .accessibilityHidden(true)
    }

    /// The checkbox ring's colour for each priority.
    static func color(_ priority: TaskPriority) -> Color {
        switch priority {
        case .high: OL.danger
        case .medium: OL.amber
        case .low: OL.info
        case .none: OL.lineStrong
        }
    }
}

// MARK: - Timeline

/// One change on a thing's timeline (Calendar's time as space, turned on
/// its side): a node on a vertical rule, its glyph saying what kind of
/// change, then a sentence, its detail and the time. The rule runs on
/// down to the next node unless this is the last.
struct OLTimelineNode: View {
    let symbol: String
    var tint: Color
    let text: String
    var detail: String?
    let time: String
    var isFirst = false
    var isLast = false
    @ScaledMetric(relativeTo: .footnote) private var node: CGFloat = 30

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
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(text)
                        .font(OLFont.note.weight(.medium))
                        .foregroundStyle(OL.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(time)
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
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
}
