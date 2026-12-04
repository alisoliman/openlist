//
//  OLPalette.swift
//  SharediOS
//
//  The iPhone and iPad app's base palette: ink on neutral grounds, from
//  round 4 of the design critique (December 2026), when the owner retired
//  the honey accent. Printed by
//
//      python3 docs/design/ios-taste/derive_tokens.py --palette
//
//  which holds the same values as `BASE`. Light mode is white and Apple's
//  system greys, dark a neutral near-black under them; the ink is
//  apple.com's near-black and near-white, and it is the accent too. Colour
//  stays where it means something: a list's or label's own colour
//  (`ListAccent`, the person's), red for late and green for done, the honey
//  palette's own two, kept.
//
//  Views don't draw with `Palette` directly: `OL` (OLTokens.swift) derives
//  every token from it with docs/design/ios-taste/derive_tokens.py, adding
//  the contrast the base leaves out (words on every surface, a fill's
//  words, Increase Contrast). See docs/design/IOS_TASTE.md.
//

import SwiftUI

enum Palette {

    /// systemBackground: a dashboard's page, a utility card
    static let lightSurface = Color(.sRGB, red: 1.0000, green: 1.0000, blue: 1.0000)  // #ffffff
    /// apple.com's tile grey: a dashboard's card
    static let lightCardBackground = Color(.sRGB, red: 0.9608, green: 0.9608, blue: 0.9686)  // #f5f5f7
    /// systemGroupedBackground: a utility page
    static let lightGrouped = Color(.sRGB, red: 0.9490, green: 0.9490, blue: 0.9686)  // #f2f2f7
    /// systemGray5: wells, chips, tracks, the selection
    static let lightSecondary = Color(.sRGB, red: 0.8980, green: 0.8980, blue: 0.9176)  // #e5e5ea
    /// systemGray5: a hairline
    static let lightRule = Color(.sRGB, red: 0.8980, green: 0.8980, blue: 0.9176)  // #e5e5ea
    /// systemGray: an open checkbox's ring
    static let lightBorder = Color(.sRGB, red: 0.5569, green: 0.5569, blue: 0.5765)  // #8e8e93
    /// apple.com's near-black: the ink
    static let lightTextPrimary = Color(.sRGB, red: 0.1137, green: 0.1137, blue: 0.1216)  // #1d1d1f
    /// apple.com's secondary grey
    static let lightTextSecondary = Color(.sRGB, red: 0.4314, green: 0.4314, blue: 0.4510)  // #6e6e73
    /// the ink: the accent is the ink
    static let lightPrimary = Color(.sRGB, red: 0.1137, green: 0.1137, blue: 0.1216)  // #1d1d1f
    /// a neutral near-black: every page
    static let surface = Color(.sRGB, red: 0.0549, green: 0.0549, blue: 0.0627)  // #0e0e10
    /// secondarySystemBackground: a dashboard's card
    static let cardBackground = Color(.sRGB, red: 0.1098, green: 0.1098, blue: 0.1176)  // #1c1c1e
    /// tertiarySystemBackground: a utility card, row or sheet
    static let elevated = Color(.sRGB, red: 0.1725, green: 0.1725, blue: 0.1804)  // #2c2c2e
    /// systemGray4: wells, chips, tracks, the selection
    static let secondary = Color(.sRGB, red: 0.2275, green: 0.2275, blue: 0.2353)  // #3a3a3c
    /// systemGray3: a hairline
    static let rule = Color(.sRGB, red: 0.2824, green: 0.2824, blue: 0.2902)  // #48484a
    /// systemGray: an open checkbox's ring
    static let border = Color(.sRGB, red: 0.5569, green: 0.5569, blue: 0.5765)  // #8e8e93
    /// systemGray2: a picked segment, as UISegmentedControl's
    static let raised = Color(.sRGB, red: 0.3882, green: 0.3882, blue: 0.4000)  // #636366
    /// apple.com's near-white: the ink
    static let textPrimary = Color(.sRGB, red: 0.9608, green: 0.9608, blue: 0.9686)  // #f5f5f7
    /// apple.com's secondary grey
    static let textSecondary = Color(.sRGB, red: 0.6314, green: 0.6314, blue: 0.6510)  // #a1a1a6
    /// the ink: the accent is the ink
    static let primary = Color(.sRGB, red: 0.9608, green: 0.9608, blue: 0.9686)  // #f5f5f7
    /// the honey palette's green, kept: done
    static let success = Color(.sRGB, red: 0.2471, green: 0.7020, blue: 0.3843)  // #3fb362
    /// the honey palette's red, kept: late, destructive
    static let error = Color(.sRGB, red: 0.8510, green: 0.2549, blue: 0.2549)  // #d94141
}
