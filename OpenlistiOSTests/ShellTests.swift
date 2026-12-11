//
//  ShellTests.swift
//  OpenlistiOSTests
//

import Testing
@testable import OpenlistiOS

/// The app shell's colours: the selection wash the dock and the iPad sidebar
/// draw (`OL.Pair.selection`), and the Live Activity's Done.
@MainActor
struct ShellTests {
    private static func values(_ pair: OLColorPair) -> [(name: String, value: UInt32, increased: Bool)] {
        [("light", pair.light, false), ("dark", pair.dark, false),
         ("increased light", pair.increasedLight, true), ("increased dark", pair.increasedDark, true)]
    }

    /// The dock's tab on show is its glyph in the ink on the selection well,
    /// and the others' glyphs in the bars' icon grey on the dock's glass:
    /// 4.5:1, 7:1 with Increase Contrast.
    @Test func placeGlyphsReadOnTheDock() {
        let checks: [(words: OLColorPair, on: OLColorPair, name: String)] = [
            (OL.Pair.ink, OL.Pair.selection, "ink on the selection"),
            (OL.Pair.accentText, OL.Pair.selection, "the accent's words on the selection"),
            (OL.Pair.icon, OL.Pair.dock, "icons on the dock"),
        ] + OL.Pair.items.map { ($0.text, OL.Pair.selection, "a place's words on the selection") }
        for (pair, background, name) in checks {
            for (word, washed) in zip(Self.values(pair), Self.values(background)) {
                let ratio = OLColorMath.contrast(word.value, washed.value)
                #expect(ratio >= (word.increased ? 7 : 4.5), "\(name), \(word.name): \(ratio)")
            }
        }
    }

    /// Mixing goes channel by channel, and the selection wash is a neutral
    /// step off the dock.
    @Test func mixingAndTheSelectionWash() {
        #expect(OLColorPair.mix(0x000000, 0xFFFFFF, 0.4) == 0x666666)
        #expect(OLColorPair.mix(0xFCFBF7, 0xFCFBF7, 0.2) == 0xFCFBF7)
        // The shell's selection is the canvas's tab well over the dock's
        // glass, as derive_tokens.py sets it: a neutral step off the dock.
        #expect(OL.Pair.selection.light == OL.Tint.tabSelected.over(OL.Pair.dock).light)
        #expect(OL.Pair.selection.dark == OL.Tint.tabSelected.over(OL.Pair.dock).dark)
        #expect(OLColorMath.luminance(OL.Pair.selection.light) < OLColorMath.luminance(OL.Pair.dock.light))
    }

    /// A back link names where it goes, cut at a word with an ellipsis when
    /// the title is too long for the bar, never a bare "Back".
    @Test func backLinksNameTheirPage() {
        #expect(OLBackButton.shown("Weekend in Kyoto") == "Weekend in Kyoto")
        #expect(OLBackButton.shown("Write interview feedback for Priya") == "Write interview…")
        #expect(OLBackButton.shown("Supercalifragilisticexpialidocious") == "Supercalifragilisti…")
    }

    /// Done stays readable on the Live Activity's primary fill in both contrast settings.
    @Test func liveActivityDoneReads() {
        #expect(OLColorMath.contrast(OL.Pair.onAccent.dark, OL.Pair.accent.dark) >= 4.5)
        #expect(OLColorMath.contrast(OL.Pair.onAccent.increasedDark, OL.Pair.accent.increasedDark) >= 7)
    }
}
