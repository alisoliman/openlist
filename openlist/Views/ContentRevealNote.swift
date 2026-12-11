import SwiftUI

/// Report a laid-out note card so the page can refine its initial row scroll.
struct ContentRevealNoteReadyKey: PreferenceKey {
    static var defaultValue: UUID? { nil }
    static func reduce(value: inout UUID?, nextValue: () -> UUID?) {
        value = nextValue() ?? value
    }
}

/// Non-task notes have no details card to edit them in. Reveal the matching passage in
/// its owning document, with the full retained note available for reading.
/// It reads as the design's note block, with the match marked as its search
/// hits have it.
struct ContentRevealNote: View {
    let text: String
    let query: String
    let requestID: UUID?
    @State private var hasAppeared = false
    @State private var showsFullNote = false
    @AccessibilityFocusState private var isAccessibilityFocused: Bool

    var body: some View {
        let snippet = SearchProjection.snippet(text, matching: query)
        // A short note shows whole, line breaks and all.
        let isWhole = snippet == text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        VStack(alignment: .leading, spacing: 6) {
            NXCapsTitle(text: "Matched note")
                .accessibilityAddTraits(.isHeader)
            note(highlighted(isWhole ? text : snippet))
            if !isWhole {
                NXDisclosureButton("Full Note", isExpanded: $showsFullNote)
                if showsFullNote { note(AttributedString(text)) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(NX.ink(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search result in note")
        // VoiceOver goes to the match; the keyboard stays with the page's
        // keys, and no focus ring is drawn around a card the design has none on.
        .accessibilityFocused($isAccessibilityFocused)
        .preference(key: ContentRevealNoteReadyKey.self, value: hasAppeared ? requestID : nil)
        .onAppear { hasAppeared = true }
        .onDisappear { hasAppeared = false }
        .task(id: requestID) {
            guard requestID != nil else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            isAccessibilityFocused = true
        }
    }

    /// The design's note type: 13/1.55 in the secondary ink.
    private func note(_ value: AttributedString) -> some View {
        let font = NSFont.systemFont(ofSize: NXType.body)
        let leading = max(0, NXType.body * 1.55 - (font.ascender - font.descender + font.leading))
        return Text(value)
            .font(.system(size: NXType.body))
            .lineSpacing(leading)
            .foregroundStyle(NX.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    /// The match as search marks it: the ink on the match's honey
    /// (`NX.matchWash`), in the note's own weight.
    private func highlighted(_ excerpt: String) -> AttributedString {
        var value = AttributedString(excerpt)
        if let range = value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
            value[range].foregroundColor = NX.ink
            value[range].backgroundColor = NX.matchWash
        }
        return value
    }
}
