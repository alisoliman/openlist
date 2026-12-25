//
//  OLSheetParts.swift
//  OpenlistiOS
//

import SwiftUI

// The design canvas's sheet and page parts for the task's page and
// the pages it opens (`PhoneTask`, `PhoneLabels`, `PhoneRepeat`,
// `PhoneRepeatMove`, `PhoneListStyle`, `PhoneMorning`, `PhoneDraft`): pill
// buttons, chips in wells, the sheets' title and their segmented controls.

// MARK: - Pill buttons

/// The canvas's capsule buttons: the ink one that says what happens
/// ("Just this time", "Move all to today", "Keep all"), a quiet one on a
/// well ("One by one", "Dismiss"), and the red-washed one for deleting.
/// They press to 0.96 as every custom tappable does.
struct OLPillStyle: ButtonStyle {
    enum Kind: Equatable {
        /// Ink, with white words (near-black words in dark).
        case ink
        /// A well (`.06`) with ink words.
        case well
        /// The deadline red's wash, with red words.
        case danger
    }

    var kind: Kind = .ink
    var height: CGFloat = 44
    var block = false
    var font: Font = .subheadline.weight(.semibold)
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 0)
            .frame(maxWidth: block ? .infinity : nil, minHeight: height)
            .background(background, in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
            .scaleEffect(configuration.isPressed && !style.reduceMotion ? OLStyle.pressScale : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(style.animation(OLStyle.press), value: configuration.isPressed)
            .hoverEffect(.lift, isEnabled: isEnabled)
    }

    private var foreground: Color {
        guard isEnabled else { return OL.muted }
        return switch kind {
        case .ink: OL.onAccent
        case .well: OL.ink
        case .danger: OL.danger
        }
    }

    private var background: Color {
        guard isEnabled else { return OL.sunken }
        return switch kind {
        case .ink: OL.accent
        case .well: OL.Tint.wellSheet.color
        case .danger: OL.Tint.dangerWash.color
        }
    }
}

extension ButtonStyle where Self == OLPillStyle {
    static func olPill(_ kind: OLPillStyle.Kind = .ink, height: CGFloat = 44, block: Bool = false,
                       font: Font = .subheadline.weight(.semibold)) -> OLPillStyle {
        OLPillStyle(kind: kind, height: height, block: block, font: font)
    }
}

extension OL.Tint {
    /// The quiet buttons' well on a white sheet or card: `.06` ink.
    static let wellSheet = OLTint(light: 0x111214, 0.06, dark: 0xFFFFFF, 0.08, increased: 0.12, 0.16)
}

// MARK: - Property chips

/// A property of a task in a well (`PhoneTask`): 36 high, 14 pt medium, a
/// glyph before its words. The date's chip stands on a stronger well.
struct OLWellChip<Glyph: View>: View {
    let title: String
    var strong = false
    var tint: Color?
    @ViewBuilder var glyph: Glyph
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, strong: Bool = false, tint: Color? = nil, @ViewBuilder glyph: () -> Glyph) {
        self.title = title
        self.strong = strong
        self.tint = tint
        self.glyph = glyph()
    }

    var body: some View {
        // At the accessibility sizes the words wrap rather than cut off.
        let large = dynamicTypeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 8) {
            glyph
            Text(title)
                .lineLimit(large ? 4 : 1)
                .multilineTextAlignment(.leading)
        }
        .font(OLFont.chip)
        .foregroundStyle(tint ?? OL.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, large ? 8 : 0)
        .frame(minHeight: 36)
        .background(strong ? OL.Tint.chipStrong.color : OL.sunken, in: shape)
        .contentShape(.hoverEffect, shape)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

extension OLWellChip where Glyph == OLChipSymbol {
    init(_ title: String, symbol: String, strong: Bool = false, tint: Color? = nil, symbolTint: Color? = nil) {
        self.init(title, strong: strong, tint: tint) { OLChipSymbol(name: symbol, tint: symbolTint) }
    }
}

/// A chip's SF Symbol, 15 pt, scaled with the words.
struct OLChipSymbol: View {
    let name: String
    var tint: Color?
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 15

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(tint ?? OL.ink)
            .accessibilityHidden(true)
    }
}

extension OL.Tint {
    /// The date chip's well: `.12` ink, the selected well's strength.
    static let chipStrong = OLTint(light: 0x111214, 0.12, dark: 0xFFFFFF, 0.16, increased: 0.18, 0.24)
}

// MARK: - Sheets

/// A sheet's title as the canvas sets it: 20 pt bold, a little tight.
struct OLSheetTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.weight(.bold))
            .tracking(-0.3)
            .foregroundStyle(OL.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A small section label in a sheet: "Labels", "Next one counts from".
struct OLSheetLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(OLFont.meta.weight(.semibold))
            .foregroundStyle(OL.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The canvas's bottom sheet (`PhoneLabels`, `PhoneRepeat`,
/// `PhoneListStyle`, `PhoneRepeatMove`): white, 36 pt corners and the
/// grabber, as tall as what it holds, scrolling once that's taller than the
/// screen (at the largest text sizes).
struct OLFittedSheet<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { measured in
                    if abs(measured - height) > 0.5 { height = measured }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(height > 0 ? [.height(height)] : [.medium])
        .presentationBackground(OL.card)
        .presentationCornerRadius(36)
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Segmented

/// The canvas's segmented control in a sheet (`PhoneRepeat`): a `.06` well
/// with 13 pt corners, 44 pt targets, the picked one white and raised,
/// its words semibold. The white piece slides between them on a spring,
/// with a selection tick.
struct OLSegments<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var identifier: String?
    @Environment(\.olStyle) private var style
    @Environment(\.colorScheme) private var scheme
    @Namespace private var namespace

    init(_ options: [(value: Value, title: String)], selection: Binding<Value>, identifier: String? = nil) {
        self.options = options
        _selection = selection
        self.identifier = identifier
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isOn = option.value == selection
                Button {
                    withAnimation(style.animation(OLStyle.snappy)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(isOn ? .semibold : .medium))
                        .foregroundStyle(OL.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(scheme == .dark ? OL.raised : Color.white)
                                    .shadow(color: OL.ink.opacity(scheme == .dark ? 0 : 0.12), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "piece", in: namespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier(identifier.map { "\($0).\(index)" } ?? "", isEnabled: identifier != nil)
            }
        }
        .padding(3)
        .background(OL.Tint.wellSheet.color, in: .rect(cornerRadius: 13, style: .continuous))
        .olHaptic(.selection, trigger: selection)
    }
}

// MARK: - Choices

/// A sheet's list of choices (`PhoneRepeat`'s Never … Every month): 48 pt
/// rows, the picked one on a `.10` well with a ✓, the well sliding to a
/// new pick.
struct OLChoiceList<Value: Hashable>: View {
    struct Choice: Identifiable {
        let value: Value
        let title: String
        var detail: String?
        var id: Value { value }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    let choices: [Choice]
    let selection: Value
    let pick: (Value) -> Void
    var identifier: String?
    @Environment(\.olStyle) private var style
    @Namespace private var namespace

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                let isOn = choice.value == selection
                Button { pick(choice.value) } label: {
                    HStack(spacing: 12) {
                        let layout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 12))
                        layout {
                            Text(choice.title)
                                .font(.body)
                                .foregroundStyle(OL.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let detail = choice.detail {
                                Text(detail)
                                    .font(OLFont.meta)
                                    .foregroundStyle(OL.muted)
                                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        // Keep the detail column fixed when the tick moves.
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(OL.ink)
                            .opacity(isOn ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(OL.Tint.wellStrong.color)
                                .matchedGeometryEffect(id: "choice", in: namespace)
                        }
                    }
                    .contentShape([.interaction, .hoverEffect], OLTaskRowMetrics.highlightShape)
                }
                .buttonStyle(OLPressStyle(scale: 0.98))
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier(identifier.map { "\($0).\(index)" } ?? "", isEnabled: identifier != nil)
            }
        }
        .animation(style.animation(OLStyle.snappy), value: selection)
        .olHaptic(.selection, trigger: selection)
    }
}

// MARK: - Glass circle

/// A 52 pt round button in a well, as the task's footer has (Trash, ▶).
struct OLWellCircle: View {
    let symbol: String
    let label: String
    var strong = false
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(strong ? OL.ink : OL.icon)
                .frame(width: 52, height: 52)
                .background(strong ? OL.Tint.chipStrong.color : OL.sunken, in: .circle)
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
    }
}

// MARK: - Focus's zoom

/// Where Focus zooms from as it opens (DESIGN.md, "Motion"): the ▶ that
/// opened it marks itself with the root's namespace and the id the navigator
/// was given.
struct OLFocusZoom {
    let namespace: Namespace.ID
}

extension EnvironmentValues {
    @Entry var olFocusZoom: OLFocusZoom?
}

extension View {
    /// Marks a ▶ that opens Focus as the zoom's source, under `id`.
    @ViewBuilder func olFocusSource(_ id: String, zoom: OLFocusZoom?) -> some View {
        if let zoom {
            matchedTransitionSource(id: id, in: zoom.namespace) { $0.clipShape(RoundedRectangle(cornerRadius: 26)) }
        } else {
            self
        }
    }
}
