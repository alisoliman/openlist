//
//  ListAppearanceSheet.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// A list's Icon & colour, from its page's disc or menu, as the Mac's Icon &
/// Colour: the list colours, the suggested emoji and any other from the
/// emoji keyboard. A designed picker, not a form (docs/design/ios-taste/C.md):
/// a live miniature of the list's poster on top, then the colours as discs
/// and the emoji as a grid, each pick showing at once, one step with Undo.
struct ListAppearanceSheet: View {
    let list: TaskList
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private static let emojiColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 6)
    private static let colourColumns = [GridItem(.adaptive(minimum: 48), spacing: 4)]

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
                        Text(list.accent.title)
                            .font(OLFont.groupHeader)
                            .foregroundStyle(OLAccentTone.readable(hex))
                            .accessibilityHidden(true)
                    } content: {
                        LazyVGrid(columns: Self.colourColumns, spacing: 4) {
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
                        let plate = EmojiCell.plate(hex, scheme: scheme)
                        VStack(spacing: 0) {
                            LazyVGrid(columns: Self.emojiColumns, spacing: 4) {
                                ForEach(ListIcon.suggestions, id: \.self) { emoji in
                                    Button { env.actions.setAppearance(icon: emoji, for: list) } label: {
                                        EmojiCell(emoji: emoji, isOn: glyph == emoji, hex: hex, plate: plate)
                                    }
                                    .buttonStyle(OLPressStyle())
                                    .accessibilityAddTraits(glyph == emoji ? .isSelected : [])
                                    .accessibilityIdentifier("appearance.icon.\(emoji)")
                                }
                            }
                            .padding(10)
                            .olFeedback(.selection, trigger: glyph)
                            otherEmoji(glyph, hex: hex)
                        }
                        .olCard()
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The emoji keyboard has no key that puts it away.
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("appearance.scroll")
        }
        .padding(.horizontal, OLMetrics.gutter)
        .presentationDetents([.large])
        .olSheet()
    }

    /// Any emoji the suggestions don't have, from the emoji keyboard, with
    /// the list's own beside it while it's one of those.
    private func otherEmoji(_ glyph: String, hex: UInt32) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "face.smiling").foregroundStyle(OL.muted).accessibilityHidden(true)
            EmojiField(prompt: "Any emoji") { env.actions.setAppearance(icon: $0, for: list) }
                .frame(maxWidth: .infinity)
            if !ListIcon.suggestions.contains(glyph), !ListIcon.isSymbolName(glyph) {
                EmojiCell(emoji: glyph, isOn: true, hex: hex)
                    .frame(width: 48)
                    .accessibilityAddTraits(.isSelected)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { OLSeparatorLine(separator: .inset(16)) }
    }
}

/// An emoji to pick, on a plate of the list's colour, light in either
/// appearance: dark emoji (paw prints, a bicycle, a wrench) would sink into
/// a dark sheet. The list's own is on its colour's palest tone and
/// ringed in its colour, so the pick shows in the list's own hue, by the
/// ring's shape as well as its colour.
private struct EmojiCell: View {
    let emoji: String
    let isOn: Bool
    let hex: UInt32
    /// Under the others (`plate(_:scheme:)`).
    var plate: Color = .clear

    /// The colour's palest light tone, which stays light in the dark too, a
    /// little over a third of the way over the sheet's card, dark or light:
    /// a lift under each glyph rather than a tile.
    static func plate(_ hex: UInt32, scheme: ColorScheme) -> Color {
        OLColorPair.color(OLColorPair.posterTone(hex, tier: 1).light, opacity: scheme == .dark ? 0.38 : 0.35)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Text(emoji)
            .font(.system(size: 26))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background { shape.fill(isOn ? OLAccentTone.pale(hex) : plate) }
            .overlay { if isOn { shape.strokeBorder(OLAccentTone.readable(hex), lineWidth: 2.5) } }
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
