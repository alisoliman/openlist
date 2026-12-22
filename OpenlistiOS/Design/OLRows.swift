//
//  OLRows.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C18 Tiles and list glyphs

/// A list's icon: the symbol it wears in its colour, else a ring in its
/// colour. An emoji, from older versions or other devices, is no longer
/// drawn (DESIGN.md, "List icons"); a symbol name is never drawn as its name.
struct OLListGlyph: View {
    let icon: String
    var accent: Color = OL.muted
    /// The design's size: 20 in a tile, 30 on a list card's band, 32 on a page.
    var size: CGFloat = 20
    /// Beside a list's name in a line of text, it grows as the text does;
    /// in a tile or a band of fixed size, it keeps its size.
    var scalesWithText = true
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    var body: some View {
        let size = scalesWithText ? size * scale : size
        Group {
            if ListIcon.isSymbolName(icon) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.8, weight: .medium))
                    .foregroundStyle(accent)
            } else {
                Circle()
                    .strokeBorder(accent, lineWidth: max(1.5, (size * 0.12).rounded()))
                    .frame(width: size * 0.8, height: size * 0.8)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A rounded square holding a glyph (`.tile`): 40 pt, radius 12; the list
/// page's is 60, radius 16, on `surface` with the card shadow.
struct OLTile: View {
    let icon: String
    var accent: Color = OL.muted
    var size: CGFloat = 40
    var fill: Color = OL.surface
    var raised = false
    var shadow: OLShadow = .card

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size >= 60 ? 16 : 12, style: .continuous)
        OLListGlyph(icon: icon, accent: accent, size: size >= 60 ? 32 : 20, scalesWithText: false)
            .frame(width: size, height: size)
            .background {
                if raised { shape.fill(fill).olShadow(shadow).olDarkRing(shape) } else { shape.fill(fill) }
            }
    }
}

/// A settings row's square (`.stile`): 30 pt, radius 8, an 18 pt glyph in
/// grey on `sunken`. Grey whatever the setting, as the Mac's screen tiles
/// are: a setting has no colour of its own.
struct OLSettingsTile: View {
    let symbol: String
    /// One of the mockups' own glyphs, in place of `symbol`.
    var icon: OLIcon?

    var body: some View {
        Group {
            if let icon { OLIconView(icon: icon, size: 18) }
            else { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)) }
        }
            .foregroundStyle(OL.muted)
            .frame(width: 30, height: 30)
            .background(OL.sunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    static func symbol(_ symbol: String) -> OLSettingsTile { OLSettingsTile(symbol: symbol) }
}

// MARK: - C16 Settings rows

/// A settings row (`.srow`): tile, label, and a trailing value with a
/// chevron, a toggle or anything else. 52 pt at least, 16/22.
struct OLSettingsRow<Trailing: View>: View {
    var tile: OLSettingsTile?
    /// A label's colour, as a dot before its name, in place of a tile.
    var dot: Color?
    let title: String
    var separator: OLSeparator = .none
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, tile: OLSettingsTile? = nil, dot: Color? = nil, separator: OLSeparator = .none,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.tile = tile
        self.dot = dot
        self.separator = separator
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            if let tile { tile }
            if let dot { OLLabelDot(color: dot, size: 8) }
            if dynamicTypeSize.isAccessibilitySize {
                stacked(spacing: 8)
            } else {
                // A value too long to sit beside its title goes under it,
                // whole, rather than cut short ("Review before…").
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        titleLabel
                        trailing
                    }
                    stacked(spacing: 2)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }

    /// The value under the title, as at the accessibility sizes.
    private func stacked(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            titleLabel
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleLabel: some View {
        Text(title)
            .font(OLFont.rowTitle)
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A settings row's value and chevron (`.val`): "Monday ›", "5 s ›".
struct OLRowValue: View {
    let text: String?
    var color: Color = OL.muted
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ text: String?, color: Color = OL.muted, showsChevron: Bool = true) {
        self.text = text
        self.color = color
        self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: 4) {
            if let text { Text(text).foregroundStyle(color) }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
            }
        }
        .font(OLFont.rowTitle)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
    }
}

/// Task detail's field rows: a 76 pt muted label, the value, a chevron. The
/// label's column widens with its text, so a larger size doesn't wrap or cut
/// it short before the value goes under it at the accessibility sizes.
struct OLFieldRow<Value: View>: View {
    let label: String
    var separator: OLSeparator = .none
    var showsChevron = true
    @ViewBuilder var value: Value
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 76

    init(_ label: String, separator: OLSeparator = .none, showsChevron: Bool = true, @ViewBuilder value: () -> Value) {
        self.label = label
        self.separator = separator
        self.showsChevron = showsChevron
        self.value = value()
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel
                    fieldValue
                }
            } else {
                HStack(spacing: 12) {
                    fieldLabel.frame(width: labelWidth, alignment: .leading)
                    fieldValue
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
        .accessibilityElement(children: .combine)
    }

    private var fieldLabel: some View {
        Text(label).font(OLFont.note).foregroundStyle(OL.muted)
    }

    private var fieldValue: some View {
        HStack(spacing: 12) {
            value
                .font(OLFont.rowTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
            }
        }
    }
}

// MARK: - C19 Search field

/// The search field (`.field`): a 44 pt `sunken` capsule with a magnifier.
/// On Lists it's a button to Find; on Find, a live field with token chips,
/// and a clear button while it holds anything.
///
/// At the accessibility text sizes the chips take a line of their own above
/// the words, and the words (and the prompt) wrap rather than shrink or cut
/// off: a capsule's one line has room for neither.
struct OLSearchField<Tokens: View>: View {
    @Binding var text: String
    var prompt = "Find a task, note or #label"
    /// What VoiceOver calls the field: "Find tasks".
    var label = "Find tasks"
    @ViewBuilder var tokens: Tokens
    @FocusState private var fieldFocus: Bool
    var focus: FocusState<Bool>.Binding?
    private var activeFocus: FocusState<Bool>.Binding { focus ?? $fieldFocus }
    /// Empties the chips, while the field holds any; the clear button then
    /// shows with no text too, and empties both. Nil while it holds none.
    var clearTokens: (() -> Void)?
    /// The magnifier and clear glyphs grow with the text beside them.
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 16
    /// A line of the words (callout's 21 pt at the default size).
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 21
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var wraps: Bool { dynamicTypeSize.isAccessibilitySize }

    init(text: Binding<String>, prompt: String = "Find a task, note or #label", label: String = "Find tasks",
         focus: FocusState<Bool>.Binding? = nil, clearTokens: (() -> Void)? = nil, @ViewBuilder tokens: () -> Tokens) {
        _text = text
        self.prompt = prompt
        self.label = label
        self.focus = focus
        self.clearTokens = clearTokens
        self.tokens = tokens()
    }

    var body: some View {
        Group {
            if wraps {
                VStack(alignment: .leading, spacing: 8) {
                    if clearTokens != nil { OLFlowLayout { tokens } }
                    // The glyphs centre on the words' first line.
                    HStack(alignment: .top, spacing: 8) {
                        magnifier.frame(height: line)
                        field
                        clearButton.frame(height: line)
                    }
                }
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 8) {
                    magnifier
                    tokens
                    field
                    clearButton
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(OL.surface)
                .onTapGesture { activeFocus.wrappedValue = true }
                .accessibilityHidden(true)
        }
        .olFieldBorder(focused: activeFocus.wrappedValue, radius: 6)
    }

    private var magnifier: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: glyph, weight: .medium))
            .foregroundStyle(OL.muted)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var clearButton: some View {
        if !text.isEmpty || clearTokens != nil {
                Button {
                    text = ""
                    clearTokens?()
                    activeFocus.wrappedValue = true
                } label: {
                    // A 44 pt target over the capsule's end around the glyph,
                    // which keeps its own width in the layout.
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: glyph))
                        .foregroundStyle(OL.muted)
                        .frame(width: max(44, glyph + 16), height: max(44, glyph + 16))
                        .contentShape(.rect)
                        .contentShape(.hoverEffect, .circle)
                }
                .buttonStyle(OLPressStyle())
                .padding(.horizontal, -14)
                .padding(.vertical, wraps ? -10 : 0)
                .accessibilityLabel("Clear")
        }
    }

    @ViewBuilder private var field: some View {
        let field = Group {
            if wraps {
                // A field's own prompt keeps to one line, cut short; this
                // one wraps. The field's, unseen, is still what VoiceOver reads.
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(prompt)
                            .foregroundStyle(OL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    TextField(label, text: returnEndsWord, prompt: Text(prompt).foregroundStyle(.clear), axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel(label)
                }
            } else {
                TextField(label, text: $text, prompt: Text(prompt).foregroundStyle(OL.muted))
                    .accessibilityLabel(label)
            }
        }
        .font(OLFont.rowTitle)
        .foregroundStyle(OL.ink)
        .submitLabel(.search)
        .autocorrectionDisabled()
        field.focused(activeFocus)
    }

    /// The wrapping field's text. Its Return types a line break rather than
    /// submitting, so the break ends the word as a space does and puts the
    /// keyboard away, as Search does on one line.
    private var returnEndsWord: Binding<String> {
        Binding(get: { text }, set: { typed in
            guard typed.contains(where: \.isNewline) else {
                text = typed
                return
            }
            text = String(typed.map { $0.isNewline ? " " : $0 })
            activeFocus.wrappedValue = false
        })
    }
}

extension OLSearchField where Tokens == EmptyView {
    init(text: Binding<String>, prompt: String = "Find a task, note or #label", label: String = "Find tasks",
         focus: FocusState<Bool>.Binding? = nil) {
        self.init(text: text, prompt: prompt, label: label, focus: focus, tokens: { EmptyView() })
    }
}

/// The search field drawn as a button, as Lists shows it.
struct OLSearchLink: View {
    var prompt = "Find a task, note or #label"
    let action: () -> Void
    /// The magnifier grows with the prompt beside it. Not private, so the
    /// memberwise initializer callers use stays internal.
    @ScaledMetric(relativeTo: .body) var glyph: CGFloat = 16

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: glyph, weight: .medium))
                Text(prompt)
                    .font(OLFont.rowTitle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(OL.muted)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(OL.sunken, in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel("Find")
        .accessibilityHint(prompt)
        .accessibilityAddTraits(.isSearchField)
    }
}
