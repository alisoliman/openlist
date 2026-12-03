//
//  OLPalette.swift
//  SharediOS
//
//  The iPhone and iPad app's palette, from the ios-taste skill's generator
//  (.claude/skills/ios-taste/scripts/generate_palette.py), pasted verbatim
//  below its own header. Regenerate with:
//
//      python3 .claude/skills/ios-taste/scripts/generate_palette.py \
//          --seed 38 --mode both --items 6 --app Openlist
//
//  Seed 38°, in the skill's productivity band (30–60°). Its primary sits at
//  CIE LCh hue 79°, goldenrod's own, and reads as honey/gold. Seeds 30–34 put
//  the primary at 67–73°, copper and terracotta (the cream, terracotta and
//  serif look is a known generated default); from 42° on it passes 85°, where
//  a gold as dark as white words need (L* 47–50) turns khaki and olive. 38 is
//  the seed furthest from both. Six collection items cover the app's own sets
//  (the dock's four screens, Today's sections, dashboard cards); a list's or
//  label's colour is the person's own (`ListAccent`) and stays as picked.
//
//  Views don't draw with `Palette` directly: `OL` (OLTokens.swift) derives
//  every token from it with docs/design/ios-taste/derive_tokens.py, adding
//  the contrast the generator leaves out (words on every surface, a fill's
//  words, Increase Contrast). See docs/design/IOS_TASTE.md.
//

// Generated palette for Openlist — seed hue: 38°
// Analogous harmony, WCAG contrast validated
// Usage: Palette.primary, Palette.cardBackground, etc.

import SwiftUI

enum Palette {

    // MARK: - Dark Mode

    static let primary = Color(hue: 0.1056, saturation: 0.700, brightness: 0.590)  // 30% brand — #966f2d
    static let secondary = Color(hue: 0.1056, saturation: 0.220, brightness: 0.490)  // 60% surfaces — #7c7261
    static let accent = Color(hue: 0.5226, saturation: 0.700, brightness: 0.550)  // 10% accent — #2a7e8c
    static let cardBackground = Color(hue: 0.1056, saturation: 0.120, brightness: 0.140)  // dark card
    static let surface = Color(hue: 0.1056, saturation: 0.050, brightness: 0.080)  // elevated surface
    static let textPrimary = Color.white
    static let textSecondary = Color(white: 0.65)

    // MARK: - Light Mode

    static let lightPrimary = Color(hue: 0.1056, saturation: 0.650, brightness: 0.550)  // 30% brand — #8c6a31
    static let lightSecondary = Color(hue: 0.1056, saturation: 0.100, brightness: 0.900)  // 60% surfaces — #e5ddce
    static let lightAccent = Color(hue: 0.5226, saturation: 0.550, brightness: 0.600)  // 10% accent — #448d99
    static let lightCardBackground = Color(hue: 0.1056, saturation: 0.040, brightness: 0.970)  // light card
    static let lightSurface = Color(hue: 0.1056, saturation: 0.020, brightness: 0.990)  // page background
    static let lightTextPrimary = Color(white: 0.1)
    static let lightTextSecondary = Color(white: 0.45)

    // MARK: - Collection (6 items)

    static let item0 = Color(hue: 0.0096, saturation: 0.700, brightness: 0.550)  // #8c2f2a
    static let lightItem0 = Color(hue: 0.0096, saturation: 0.450, brightness: 0.820)  // #d17873
    static let item1 = Color(hue: 0.0480, saturation: 0.400, brightness: 0.580)  // #936958
    static let lightItem1 = Color(hue: 0.0480, saturation: 0.200, brightness: 0.950)  // #f2cfc1
    static let item2 = Color(hue: 0.0864, saturation: 0.550, brightness: 0.580)  // #936c42
    static let lightItem2 = Color(hue: 0.0864, saturation: 0.350, brightness: 0.880)  // #e0ba91
    static let item3 = Color(hue: 0.1248, saturation: 0.700, brightness: 0.550)  // #8c732a
    static let lightItem3 = Color(hue: 0.1248, saturation: 0.450, brightness: 0.820)  // #d1b973
    static let item4 = Color(hue: 0.1632, saturation: 0.400, brightness: 0.460)  // #757446
    static let lightItem4 = Color(hue: 0.1632, saturation: 0.200, brightness: 0.950)  // #f2f1c1
    static let item5 = Color(hue: 0.2016, saturation: 0.550, brightness: 0.480)  // #6c7a37
    static let lightItem5 = Color(hue: 0.2016, saturation: 0.350, brightness: 0.880)  // #cfe091

    // MARK: - Semantic

    static let success = Color(hue: 0.3889, saturation: 0.65, brightness: 0.70)  // #3fb34f
    static let warning = Color(hue: 0.1111, saturation: 0.75, brightness: 0.90)  // #e6a31a
    static let error   = Color(hue: 0.0000, saturation: 0.70, brightness: 0.85)  // #d94141
}

// Seed: 38° | Mode: both | Items: 6
// Harmony: analogous (±30°) | Contrast: WCAG AA validated
// Dark text on light backgrounds, white text on dark backgrounds
