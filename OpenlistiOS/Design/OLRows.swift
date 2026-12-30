//
//  OLRows.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C18 List glyphs

/// A list's icon: the symbol it wears in its colour, else a ring in its
/// colour. An emoji, from older versions or other devices, is no longer
/// drawn (DESIGN.md, "List icons"); a symbol name is never drawn as its name.
struct OLListGlyph: View {
    let icon: String
    var accent: Color = OL.muted
    var size: CGFloat = 20
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    var body: some View {
        let size = self.size * scale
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

// MARK: - C19 Search field

/// The search field (`.field`): a 44 pt `sunken` capsule with a magnifier.
/// On Lists it's a button to Find; on Find, a live field with token chips,
/// and a clear button while it holds anything.
///
/// The filters wrap above the words, leaving space for the next search
/// term. At accessibility sizes the words and prompt wrap as well.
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
        VStack(alignment: .leading, spacing: 0) {
            if clearTokens != nil {
                OLFlowLayout(spacing: 8, lineSpacing: 16) { tokens }
                    .padding(.top, 10)
                    .padding(.bottom, 8)
            }
            if wraps {
                // The glyphs centre on the words' first line.
                HStack(alignment: .top, spacing: 8) {
                    magnifier.frame(height: line)
                    field
                    clearButton.frame(height: line)
                }
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 8) {
                    magnifier
                    field
                    clearButton
                }
                .frame(minHeight: 44)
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
            OLSearchClear(text: $text, focus: activeFocus, clearTokens: clearTokens)
                .padding(.horizontal, -14)
                .padding(.vertical, wraps ? -10 : 0)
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

/// The compact search in Activity and the pull-down overlay. Tapping the
/// empty end or clearing a query always brings the insertion point back.
struct OLSearchCapsule: View {
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let prompt: String
    let identifier: String
    var font: Font = .body

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(font.weight(.medium))
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(OL.muted))
                .font(font)
                .foregroundStyle(OL.ink)
                .focused(focus)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                OLSearchClear(text: $text, focus: focus)
                    .accessibilityIdentifier(identifier + ".clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 44)
        .contentShape(.capsule)
        .onTapGesture { focus.wrappedValue = true }
        .overlay {
            Capsule()
                .strokeBorder(OL.accentRing.opacity(focus.wrappedValue ? 0.4 : 0), lineWidth: 1)
                .animation(OLStyle.press, value: focus.wrappedValue)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct OLSearchClear: View {
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    var clearTokens: (() -> Void)?
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 16

    var body: some View {
        Button {
            text = ""
            clearTokens?()
            focus.wrappedValue = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: glyph))
                .foregroundStyle(OL.muted)
                .frame(width: max(44, glyph + 16), height: max(44, glyph + 16))
                .contentShape(.rect)
                .contentShape(.hoverEffect, .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Clear")
    }
}
