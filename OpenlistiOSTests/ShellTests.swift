//
//  ShellTests.swift
//  OpenlistiOSTests
//

import Testing
@testable import OpenlistiOS

/// The dock's glyphs and the Live Activity's Done.
@MainActor
struct ShellTests {
    private static func values(_ pair: OLColorPair) -> [(name: String, value: UInt32, increased: Bool)] {
        [("light", pair.light, false), ("dark", pair.dark, false),
         ("increased light", pair.increasedLight, true), ("increased dark", pair.increasedDark, true)]
    }

    @Test func placeGlyphsReadOnTheDock() {
        for (icon, dock) in zip(Self.values(OL.Pair.icon), Self.values(OL.Pair.dock)) {
            let ratio = OLColorMath.contrast(icon.value, dock.value)
            #expect(ratio >= (icon.increased ? 7 : 4.5), "Icons on the dock, \(icon.name): \(ratio)")
        }
    }

    @Test func mixingGoesChannelByChannel() {
        #expect(OLColorPair.mix(0x000000, 0xFFFFFF, 0.4) == 0x666666)
        #expect(OLColorPair.mix(0xFCFBF7, 0xFCFBF7, 0.2) == 0xFCFBF7)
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
