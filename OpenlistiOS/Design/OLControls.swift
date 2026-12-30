//
//  OLControls.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C12 Chips

/// A filter or search token. The selected filter uses the accent.
struct OLChip: View {
    enum Style: Equatable {
        case plain
        case on
        /// A removable filter inside the search field.
        case token
    }

    let label: String
    let style: Style
    let small: Bool
    let tint: Color?
    let dot: Color?

    init(_ label: String, style: Style = .plain, small: Bool = false, tint: Color? = nil, dot: Color? = nil) {
        self.label = label
        self.style = style
        self.small = small
        self.tint = tint
        self.dot = dot
    }

    var body: some View {
        HStack(spacing: 6) {
            if let dot { OLLabelDot(color: dot) }
            Text(label)
            if style == .token {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
        }
        .font(small || style == .token ? OLFont.chipSmall : OLFont.chip)
        .foregroundStyle(style == .on ? OL.onAccent : tint ?? OL.ink)
        .lineLimit(1)
        .padding(.horizontal, small || style == .token ? 12 : 14)
        .frame(minHeight: height)
        .background(background, in: .capsule)
        .animation(OLStyle.crossFade, value: style)
        .accessibilityAddTraits(style == .on ? .isSelected : [])
    }

    var height: CGFloat {
        style == .token ? 28 : small ? 30 : 36
    }

    private var background: Color {
        switch style {
        case .plain, .token: OL.sunken
        case .on: OL.accent
        }
    }
}

/// A chip that's a button: a destination, a filter, a triage choice.
struct OLChipButton: View {
    let chip: OLChip
    let action: () -> Void

    init(_ chip: OLChip, action: @escaping () -> Void) {
        self.chip = chip
        self.action = action
    }

    var body: some View {
        // A 44 pt target around the 28–36 pt capsule, which keeps its own
        // height in the layout.
        let slack = max(0, (44 - chip.height) / 2)
        Button(action: action) {
            chip
                .contentShape(.hoverEffect, .capsule)
                .padding(.vertical, slack)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(.vertical, -slack)
        .olFeedback(.selection, trigger: chip.style == .on)
    }
}

// MARK: - Labels

/// A label's own colour as a dot, the only colour a label shows: before its
/// name in a chip, a row or a field, which stay grey, as on the Mac.
struct OLLabelDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Chips that wrap onto more lines (`.chips`), 8 pt apart.
nonisolated struct OLFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal: proposal, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(proposal: ProposedViewSize(width: bounds.width, height: nil), subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], within: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    /// A subview at its own width, or, wider than the row, at the row's:
    /// a long list's chip shortens its name rather than running off the
    /// card's edge.
    private static func size(of subview: LayoutSubview, within limit: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        guard size.width > limit, limit.isFinite, limit > 0 else { return size }
        return subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> [Row] {
        let limit = proposal.width ?? .infinity
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], within: limit)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > limit, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

// MARK: - C14 Toggle

extension View {
    /// A native switch: on in the ink (`controlTint`).
    func olToggle() -> some View { tint(OL.controlTint) }
}

/// A binary setting as the system's switch, its track in the ink when on
/// (the design canvas draws standard switches; DESIGN.md, "Toggles").
/// `title` is its accessibility label; the row beside it shows the words.
struct OLSwitch: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(.switch)
            .labelsHidden()
            .olToggle()
            .overlay {
                if isOn && scheme == .dark && contrast == .increased {
                    Capsule().strokeBorder(OL.muted, lineWidth: 1).allowsHitTesting(false)
                }
            }
            .olFeedback(.selection, trigger: isOn)
    }
}

// MARK: - C15 Estimate

/// Estimate labels for task details and VoiceOver.
enum OLEstimateSlider {
    /// "45 minutes", "1 hour 30 minutes", for VoiceOver.
    static func spoken(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        let parts = [hours > 0 ? "\(hours) \(hours == 1 ? "hour" : "hours")" : nil,
                     rest > 0 ? "\(rest) \(rest == 1 ? "minute" : "minutes")" : nil]
        return parts.compactMap(\.self).joined(separator: " ")
    }

    /// "45 min", "1 h", "1 h 30 min".
    static func label(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}
