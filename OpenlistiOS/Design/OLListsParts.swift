//
//  OLListsParts.swift
//  OpenlistiOS
//

import SwiftUI

// Session C's parts for Lists, a list's page and its Icon & colour
// (docs/design/ios-taste/C.md): the shelf card, the page's header (its
// tile, wash and bar glyphs), the live preview, the swatch and its grid.
// Candidates for the foundation once another screen needs them.

// MARK: - A person's colour, readable

/// A list's colour (`ListAccent.hex`, kept as chosen) moved until it reads
/// at 4.5:1 (7:1 with Increase Contrast) on every surface, for figures,
/// bars and glyphs; worked out once per colour.
enum OLAccentTone {
    private static var pairs: [UInt32: OLColorPair] = [:]

    static func readablePair(_ hex: UInt32) -> OLColorPair {
        if let pair = pairs[hex] { return pair }
        let pair = OLColorPair.readable(hex)
        pairs[hex] = pair
        return pair
    }

    static func readable(_ hex: UInt32) -> Color { readablePair(hex).color }
}

// MARK: - A list's note (Lists)

/// A list's glyph on a neutral tile: its emoji (or a symbol in the colour
/// made readable) on `sunken`, radius a quarter of its side. Neutral, not
/// the list's colour (owner decision O1): the emoji is colour enough, and
/// `sunken` reads on a card and on the page's ground alike, in light, dark
/// and Increase Contrast, where a hairline draws its edge too. A fixed
/// 56 pt at every text size, as a page's icon is; 44 on a Lists card, 40
/// in Find's rows.
struct OLListTile: View {
    let icon: String
    let hex: UInt32
    var size: CGFloat = OLListTile.size
    @Environment(\.colorSchemeContrast) private var contrast

    static let size: CGFloat = 56
    /// The tile's fill, the same wherever a list's emoji sits.
    static var fill: Color { OL.sunken }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .continuous)
        // An emoji drawn small in its own box (🗻) still fills the tile.
        OLListGlyph(icon: icon.isEmpty ? "📋" : icon, accent: OLAccentTone.readable(hex),
                    size: (size * 0.6).rounded(), scalesWithText: false)
            .frame(width: size, height: size)
            .background { shape.fill(Self.fill) }
            .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
            .accessibilityHidden(true)
    }
}
