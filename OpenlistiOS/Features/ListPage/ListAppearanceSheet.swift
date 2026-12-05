//
//  ListAppearanceSheet.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// A list's Icon & colour, from its page's disc or menu, as the Mac's Icon &
/// Colour: the list colours, the suggested emoji and any other from the
/// emoji keyboard. A designed picker, not a form (docs/design/ios-taste/C.md):
/// a live miniature of the list's header on top, then the colours as discs
/// in rows as even as the width allows, and the emoji: a field for any
/// emoji first, where it shows without scrolling at every text size, then
/// the suggestions as a grid on neutral tiles. Each pick shows at once, one
/// step with Undo. It opens full height and scrolls.
struct ListAppearanceSheet: View {
    let list: TaskList
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    private static let emojiColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 6)

    var body: some View {
        let glyph = list.glyph
        let hex = list.accent.hex
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Icon & colour").font(OLFont.linkStrong).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.olLink(strong: true))
            }
            .padding(.top, 14)
            .padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    OLListPosterPreview(title: list.displayTitle, icon: glyph, hex: hex)
                    OLGroup("Colour", topSpacing: 20) {
                        // In ink, as every word is (O2): the disc says the colour.
                        Text(list.accent.title)
                            .font(OLFont.groupHeader)
                            .foregroundStyle(OL.ink)
                            .accessibilityHidden(true)
                    } content: {
                        OLEvenGrid(cell: 48, spacing: 4) {
                            ForEach(ListAccent.allCases) { accent in
                                let isOn = list.accent == accent
                                Button { env.actions.setAppearance(accent: accent, for: list) } label: {
                                    OLColourSwatch(hex: accent.hex, isOn: isOn)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(OLPressStyle())
                                .accessibilityLabel(accent.title)
                                .accessibilityAddTraits(isOn ? .isSelected : [])
                                .accessibilityIdentifier("appearance.colour.\(accent.rawValue)")
                            }
                        }
                        .padding(8)
                        .olCard()
                        .olFeedback(.selection, trigger: list.accent)
                    }
                    OLGroup("Icon", topSpacing: 20) {
                        VStack(spacing: 0) {
                            otherEmoji(glyph)
                            LazyVGrid(columns: Self.emojiColumns, spacing: 4) {
                                ForEach(ListIcon.suggestions, id: \.self) { emoji in
                                    Button { env.actions.setAppearance(icon: emoji, for: list) } label: {
                                        EmojiCell(emoji: emoji, isOn: glyph == emoji)
                                    }
                                    .buttonStyle(OLPressStyle())
                                    .accessibilityAddTraits(glyph == emoji ? .isSelected : [])
                                    .accessibilityIdentifier("appearance.icon.\(emoji)")
                                }
                            }
                            .padding(10)
                            .overlay(alignment: .top) { OLSeparatorLine(separator: .inset(16)) }
                            .olFeedback(.selection, trigger: glyph)
                        }
                        .olCard()
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            // There's more below at the larger text sizes and in an iPad's
            // shorter sheet: the indicator says so as it opens.
            .scrollIndicatorsFlash(onAppear: true)
            // The emoji keyboard has no key that puts it away.
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("appearance.scroll")
        }
        .padding(.horizontal, OLMetrics.gutter)
        .presentationDetents([.large])
        .olSheet()
    }

    /// Any emoji the suggestions don't have, from the emoji keyboard, with
    /// the list's own beside it while it's one of those. First in the card,
    /// so it's on screen as the sheet opens, whatever the text size.
    private func otherEmoji(_ glyph: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "face.smiling").foregroundStyle(OL.muted).accessibilityHidden(true)
            EmojiField(prompt: "Any emoji") { env.actions.setAppearance(icon: $0, for: list) }
                .frame(maxWidth: .infinity)
            if !ListIcon.suggestions.contains(glyph), !ListIcon.isSymbolName(glyph) {
                EmojiCell(emoji: glyph, isOn: true)
                    .frame(width: 48)
                    .padding(.vertical, 4)
                    .accessibilityAddTraits(.isSelected)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(minHeight: 52)
    }
}

/// An emoji to pick, on the neutral tile every list's emoji sits on
/// (`OLListTile.fill`, owner decision O1), so the grid reads as the icons
/// will, not as the list's colour. The list's own is ringed in ink, so the
/// pick shows by the ring's shape, not by a colour.
private struct EmojiCell: View {
    let emoji: String
    let isOn: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Text(emoji)
            .font(.system(size: 26))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background { shape.fill(OLListTile.fill) }
            .overlay {
                // With Increase Contrast every tile has its edge, as the list's own tile does.
                if isOn { shape.strokeBorder(OL.ink, lineWidth: 2.5) }
                else if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) }
            }
            .contentShape(shape)
            .contentShape(.hoverEffect, shape)
    }
}

/// A field that opens on the emoji keyboard, where the phone has one. An
/// emoji typed or pasted goes to `pick`, and the field empties and puts the
/// keyboard away, so the pick shows; whatever isn't one doesn't stay.
private struct EmojiField: UIViewRepresentable {
    let prompt: String
    let pick: (String) -> Void

    func makeUIView(context: Context) -> EmojiTextField {
        let field = EmojiTextField()
        field.placeholder = prompt
        field.font = .preferredFont(forTextStyle: .callout)
        field.adjustsFontForContentSizeCategory = true
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .done
        field.accessibilityIdentifier = "appearance.emoji"
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: EmojiTextField, context: Context) {
        context.coordinator.pick = pick
    }

    func makeCoordinator() -> Coordinator { Coordinator(pick: pick) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var pick: (String) -> Void

        init(pick: @escaping (String) -> Void) { self.pick = pick }

        @objc func changed(_ field: UITextField) {
            // Not while a keyboard is still composing what it will insert.
            guard let text = field.text, !text.isEmpty, field.markedTextRange == nil else { return }
            field.text = ""
            guard let emoji = ListIcon.emoji(in: text) else { return }
            pick(emoji)
            field.resignFirstResponder()
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return false
        }
    }
}

/// Asks for the emoji keyboard rather than the one last used.
private final class EmojiTextField: UITextField {
    // A context of its own is what lets the field choose its keyboard.
    override var textInputContextIdentifier: String? { "" }

    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}
