//
//  ShellTests.swift
//  OpenlistiOSTests
//

import Testing
@testable import OpenlistiOS

/// The app shell's colours: the selection wash the dock and the iPad sidebar
/// draw (`OLColorPair.wash`), and the Live Activity's Done.
@MainActor
struct ShellTests {
    private static func values(_ pair: OLColorPair) -> [(name: String, value: UInt32, increased: Bool)] {
        [("light", pair.light, false), ("dark", pair.dark, false),
         ("increased light", pair.increasedLight, true), ("increased dark", pair.increasedDark, true)]
    }

    /// A tab's or place's glyph and label, in its colour's words, read on its
    /// own wash: 4.5:1, 7:1 with Increase Contrast. Brick (0) is no place's
    /// colour, so it has no wash to read on (3.9:1 in light).
    @Test func identityWordsReadOnTheirWash() {
        for (index, item) in OL.Pair.items.enumerated() where index > 0 {
            let wash = OLColorPair.wash(item.fill)
            for (words, washed) in zip(Self.values(item.text), Self.values(wash)) {
                let ratio = OLColorMath.contrast(words.value, washed.value)
                #expect(ratio >= (words.increased ? 7 : 4.5), "item\(index) text on its wash, \(words.name): \(ratio)")
            }
        }
    }

    /// A list's name, in ink, on the wash of any list colour.
    @Test func inkReadsOnEveryListWash() {
        for accent in ListAccent.allCases {
            let wash = OLColorPair.listWash(accent.hex)
            for (ink, washed) in zip(Self.values(OL.Pair.ink), Self.values(wash)) {
                let ratio = OLColorMath.contrast(ink.value, washed.value)
                #expect(ratio >= (ink.increased ? 7 : 4.5), "ink on the \(accent) wash, \(ink.name): \(ratio)")
            }
        }
    }

    /// The wash is the surface with the colour through it, so it stays
    /// between the two.
    @Test func washMixesTheSurface() {
        #expect(OLColorPair.mix(0x000000, 0xFFFFFF, 0.4) == 0x666666)
        #expect(OLColorPair.mix(0xFCFBF7, 0xFCFBF7, 0.2) == 0xFCFBF7)
        let today = OLColorPair.wash(OL.Pair.items[3].fill)
        #expect(today.light == OLColorPair.mix(OL.Pair.surface.light, OL.Pair.items[3].fill.light, 0.4))
        #expect(today.dark == OLColorPair.mix(OL.Pair.surface.dark, OL.Pair.items[3].fill.dark, 0.2))
    }

    /// The Live Activity's Done: the success words' green as the fill, its
    /// words the green darkened, on the dark palette it always draws.
    @Test func liveActivityDoneReads() {
        #expect(OLColorMath.contrast(OL.Pair.onSuccess.dark, OL.Pair.successText.dark) >= 4.5)
        #expect(OLColorMath.contrast(OL.Pair.onSuccess.increasedDark, OL.Pair.successText.increasedDark) >= 7)
    }
}
