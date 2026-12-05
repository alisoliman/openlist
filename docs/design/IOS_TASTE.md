# iOS taste: the iPhone and iPad design foundation

The shared design API for Openlist's iPhone and iPad app after applying the
`ios-taste` skill (`.claude/skills/ios-taste/`) literally. Feature sessions
redesigning screens in `OpenlistiOS/Features/` should need nothing but this
file. It replaces parts of the HIG pass in
[`APPLE_DESIGN_REVIEW.md`](../APPLE_DESIGN_REVIEW.md) on iPhone and iPad; the
Mac copies its colour values ([`TASTE.md`](TASTE.md)). The palette is ink on
neutral grounds (below); it replaced the honey of rounds 1–3.

Where the code lives:

| What | File |
| --- | --- |
| The generated palette, verbatim | `SharediOS/OLPalette.swift` (`enum Palette`) |
| Tokens derived from it | `SharediOS/OLTokens.swift` (`OL`, `OL.Pair`, `OLCollectionColor`, `OLPalette` for widgets) |
| Run-time colour maths (posters) | `SharediOS/OLColorMath.swift` |
| The derivation | `docs/design/ios-taste/derive_tokens.py` |
| Type roles | `OpenlistiOS/Design/OLTypography.swift` |
| Modes, cards, mesh | `OpenlistiOS/Design/OLSurfaces.swift` |
| Hero metric, sparkline, composition bar | `OpenlistiOS/Design/OLMetricViews.swift` |
| Ring, bar, pill toggle | `OpenlistiOS/Design/OLControls.swift` |
| Button hierarchy | `OpenlistiOS/Design/OLButtons.swift` |
| Skeleton empty state | `OpenlistiOS/Design/OLCards.swift` |
| Poster, glass monogram, glass action | `OpenlistiOS/Design/OLPoster.swift` |
| Screen identities | `OpenlistiOS/Design/OLIdentity.swift` |
| Everything on one page | `OpenlistiOS/Design/ComponentGallery.swift` (Debug: Settings, or launch with `OpenlistComponentGallery=1`; `OpenlistGalleryPage=5…7` for the new parts) |
| Invariants | `OpenlistiOSTests/DesignTokenTests.swift` |

## The palette: ink on neutral grounds

From round 4 of the design critique (December 2026) the palette is the
owner's: an ink accent on neutral grounds, on iPhone, iPad, Mac and the
widgets. It replaces the ios-taste generator's seed-38 honey of rounds 1–3.

- **The accent is the ink.** Near-black `1D1D1F` in light mode, near-white
  `F5F5F7` in dark, pure black and white with Increase Contrast. Primary
  buttons, the +, selection, rings, hero numbers, the star, switches and the
  heatmap all draw in it; words on its fill are the page's colour
  (`onAccent`).
- **Neutral grounds, one page.** Every page in light mode sits on the
  grouped grey `F2F2F7` under white cards, Today and Work as much as Inbox,
  Lists and Settings (the owner's call, round 5: a dashboard on white with
  grey cards made the ground change as you moved between tabs); wells and
  chips are `E5E5EA`, which stands off both the card (ΔE 9.3) and the page
  (ΔE 4.6). A neutral near-black in dark, `0E0E10`, under `1C1C1E` cards,
  `2C2C2E` rows and sheets, `3A3A3C` wells. Apple's greys carry their own faint cool cast
  (a few percent of saturation at 240°), which is what reads as "system";
  nothing is warm.
- **Colour only where it means something.** Each list's and label's own
  colour (`Shared/ListAccent.swift`, values unchanged, its tints derived at
  run time on the new grounds), red for late and destructive, and green for
  the done tick. A list's colour shows as its dot, its progress fill and a
  faint wash at the top of its card, its page and a triage card
  (`OLListTint`, below); every word is ink, numerals and eyebrows included,
  and a list's emoji sits on a neutral tile (`OL.sunken`), not one in its
  colour. Nothing else has a hue: no gold, honey, ochre, amber or
  cream anywhere, and the honey palette's teal (`info`, `highlight`) and its
  warm collection are neutral too.

Calm comes from the ink's few strengths, and life from the list colours,
the serif titles, the rounded hero figures and the depth of cards and
glass. One filled ink button per screen is the primary; everything else is
a quiet well (`accentSoft`) or words.

## How tokens are derived

Never pick a colour by hand. `docs/design/ios-taste/derive_tokens.py` holds
the base, `BASE` (the same values `SharediOS/OLPalette.swift` spells out as
`enum Palette`): Apple's system backgrounds and greys, apple.com's ink and
secondary grey, and the honey palette's red and green, kept. From it the
script derives every `OL.Pair`:

- **Surfaces are the base's own.** Each dark layer is at least ΔE 4.5 from
  the one beneath (tested at 3).
- **Contrast is reached by walking lightness.** A colour that words or rings
  must read against moves its HSL lightness, at its own hue and saturation,
  in 0.5% steps until the ratio holds against every surface it can sit on
  (ground, card, canvas, surface, sunken, accentSoft): darker in light mode,
  lighter in dark. A colour that already meets it stays as the base has it.
- **Increase Contrast continues the same walk** from the standard value to
  the stricter ratio: 7:1 for words, 4.5:1 for rings and symbols, 3:1 for
  hairlines against a card. The ink goes to pure black and white.
- **Fills carry their words.** The ink's fill carries the page's colour at
  7:1 or more in every variant; the collection's neutral fills carry the
  ink at 4.5:1 (7:1).
- **Soft chips** (`dangerSoft`, `successSoft`) are the status hue at a well's
  luminance, so words read on them as on the well.

To change anything, change the base or the script, then:

```sh
python3 docs/design/ios-taste/derive_tokens.py            # Swift literals for OL.Pair
python3 docs/design/ios-taste/derive_tokens.py --report   # each token's worst contrast
python3 docs/design/ios-taste/derive_tokens.py --markdown # the table below
python3 docs/design/ios-taste/derive_tokens.py --palette  # the enum Palette for OLPalette.swift
```

and paste. `DesignTokenTests` fails if a token loses contrast, a variant,
its link to the base, or picks up a hue it has no reason for
(`onlyMeaningCarriesAHue`).

## Tokens

Use `OL.x` in views (it follows appearance and Increase Contrast);
`OL.Pair.x` holds the four values for tests and widgets; widgets and the Live
Activity use `OLPalette(scheme, contrast:)`, which fixes one appearance.
`Palette` itself is not for views: it lacks the contrast work.

### Roles

| Role | Tokens | Use |
| --- | --- | --- |
| Pages | `ground` (dashboard), `canvas` (utility; the same near-black as `ground` in dark) | Behind everything; `OLScreen(mode:)` picks |
| Cards | `card` (dashboard), `surface` (utility card, row, sheet) | `olCard()` / `OLCard` pick by mode |
| Wells | `sunken`, `band` | Chips, tracks, segmented controls, a list's band |
| Picked part | `raised` | The picked segment, view or pill part on a well (`OLPickedPart`): white in light, systemGray2 in dark, as `UISegmentedControl`'s |
| Lines | `line` (hairline), `lineStrong` (open checkbox, 3:1) | Separators, edges |
| Words | `ink`, `muted` | Body and secondary text (`muted` is the "whisper") |
| The accent | `accent` (fill), `onAccent` (the page's colour), `accentText` (words), `accentRing` (rings, bars, symbols), `accentSoft` (quiet buttons, soft fills), `controlTint` | Primary actions, the +, on-states, links, hero figures, rings: all the ink |
| Selection | `OL.selectionWash` (`selection`) | The dock's tab, the iPad sidebar's row, an open row: a neutral step |
| Retired hues | `highlight`, `onHighlight`, `info`, `amber` | Kept so no view breaks: a dark neutral fill under white, and the secondary grey (low priority, a calendar's events, what drew in amber) |
| Status | `danger`/`onDanger`/`dangerSoft`, `success`/`onSuccess`/`successText`/`successSoft` | Late, destructive hold, done |
| Star | `star`, `starText` | The ink |
| Floating bars | `floatingBar`, `onTray` | Select's bar: a neutral dark in both appearances, never the page's near-black. The tray draws in the other appearance's colours instead (see Restyled chrome); `tray` is kept only for the gallery |
| Rings | `OL.ringColors` (`ringStart`, `star`, `ringEnd`) | A ring's gradient: a step off the ink into the ink |
| Heatmap | `OL.heat(level)` (uses `heatEmpty`) | Activity's squares: the ink at four strengths |
| Collection | `OL.collection[0…5]` (`fill`, `text`) | The app's own sets: six neutral steps, the ink for words |

`accent` is a fill for `onAccent` words. Words in the accent are
`accentText`, rings, bars and glyphs `accentRing`: all three are the ink, so
the distinction is now one of role, kept so a future accent can split them
again. A native `Toggle` tinted `controlTint` takes the ink in light and
systemGray `8E8E93` in dark, where its white knob would vanish on a
near-white track.

### Values

| Token | Light | Dark | Increased light | Increased dark | From |
| --- | --- | --- | --- | --- | --- |
| `ground` | `F2F2F7` | `0E0E10` | `F2F2F7` | `0E0E10` | systemGroupedBackground / a neutral near-black: a dashboard's page (the utility page's too) |
| `card` | `FFFFFF` | `1C1C1E` | `FFFFFF` | `1C1C1E` | White / secondarySystemBackground: a dashboard's card (white in light, as a utility card) |
| `canvas` | `F2F2F7` | `0E0E10` | `F2F2F7` | `0E0E10` | systemGroupedBackground / the near-black: a utility page (the dashboard's ground in both) |
| `surface` | `FFFFFF` | `2C2C2E` | `FFFFFF` | `2C2C2E` | White / tertiarySystemBackground: a utility card, row or sheet |
| `sunken` | `E5E5EA` | `3A3A3C` | `E5E5EA` | `3A3A3C` | systemGray5 / systemGray4: wells, chips, tracks, bands |
| `accentSoft` | `E5E5EA` | `3A3A3C` | `E5E5EA` | `3A3A3C` | The well: the ink's quiet buttons and soft fills (Fit, play), ink words on it |
| `line` | `E5E5EA` | `48484A` | `8E8E93` | `757579` | systemGray5 / systemGray3; 3:1 on a card with Increase Contrast (systemGray in light) |
| `lineStrong` | `828288` | `8E8E93` | `66666C` | `A3A3A7` | systemGray at 3:1: an open checkbox's ring |
| `ink` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | apple.com's near-black / near-white; black and white with Increase Contrast |
| `muted` | `65656A` | `A4A4A8` | `4A4A4D` | `CBCBCD` | apple.com's secondary grey at 4.5:1 |
| `raised` | `FFFFFF` | `636366` | `FFFFFF` | `58585A` | White / systemGray2, ink at 4.5:1 (7:1): the picked part on a well |
| `accent` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: filled buttons, the +, on-states, the selection's mark, the heatmap |
| `onAccent` | `FFFFFF` | `0E0E10` | `FFFFFF` | `0E0E10` | White / the page: words on the accent |
| `accentText` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: links, the tab on show, hero figures |
| `controlTint` | `1D1D1F` | `8E8E93` | `000000` | `6C6C70` | The ink in light; systemGray in dark, under a native switch's white knob (3.3:1, 5:1 with Increase Contrast) |
| `star` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: the star |
| `starText` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: Starred |
| `highlight` | `3A3A3C` | `48484A` | `2C2C2E` | `3A3A3C` | systemGray4's dark / systemGray3 under white words: badges (no colour of its own) |
| `onHighlight` | `FFFFFF` | `FFFFFF` | `FFFFFF` | `FFFFFF` | White: words on the highlight |
| `info` | `65656A` | `A4A4A8` | `4A4A4D` | `CBCBCD` | The secondary grey: low priority, a calendar's events (no colour of its own) |
| `danger` | `C52727` | `E78989` | `901C1C` | `F2C0C0` | The red at 4.5:1, on its soft chip too |
| `dangerSoft` | `F9E0E0` | `721717` | `F9E0E0` | `721717` | The red at a well's lightness |
| `onDanger` | `FFFFFF` | `711717` | `FFFFFF` | `711717` | White in light mode; The red darkened under the light danger in dark |
| `success` | `349551` | `3FB362` | `297540` | `41B965` | The green at 3:1: a done tick |
| `onSuccess` | `FFFFFF` | `153C21` | `FFFFFF` | `0A1C0F` | White in light mode; The green darkened on the light success in dark: Done's tick |
| `successText` | `297540` | `42BB66` | `1D532D` | `98DBAC` | The green at 4.5:1, on its soft chip too |
| `successSoft` | `CDEED7` | `174324` | `CDEED7` | `174324` | The green at a well's lightness |
| `amber` | `65656A` | `A4A4A8` | `4A4A4D` | `CBCBCD` | Retired (no amber): the secondary grey, for what drew medium priority |
| `tray` | `1C1C1E` | `3A3A3C` | `1C1C1E` | `3A3A3C` | The dark card / its well: the tray and the bulk bar |
| `onTray` | `FFFFFF` | `FFFFFF` | `FFFFFF` | `FFFFFF` | White: words on the tray |
| `floatingBar` | `2C2C2E` | `3A3A3C` | `1C1C1E` | `48484A` | Dark mode's utility card in light, its well in dark; with Increase Contrast a layer further from the page: the floating bars, the tray and Select's actions. White reads on it at 7:1 in each |
| `ringStart` | `3A3A3C` | `D1D1D6` | `000000` | `FFFFFF` | systemGray4's dark / systemGray4's light, a step off the ink: a ring's start (the ink with Increase Contrast) |
| `ringEnd` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a ring's end |
| `warmShadow` | `000000` | `000000` | `000000` | `000000` | Black: the light mode's shadows (no longer warm; the name stays) |
| `heatEmpty` | `EBEBF0` | `2C2C2E` | `E5E5EA` | `3A3A3C` | A heatmap's empty day: a quiet well, a layer stronger with Increase Contrast |
| `item0` | `F2F2F7` | `2C2C2E` | `F2F2F7` | `2C2C2E` | Neutral step 0, ink on it: card meshes and the app's own chips |
| `item0Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `item1` | `EFEFF4` | `303032` | `EFEFF4` | `303032` | Neutral step 1, ink on it: card meshes and the app's own chips |
| `item1Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `item2` | `ECECF1` | `343436` | `ECECF1` | `343436` | Neutral step 2, ink on it: card meshes and the app's own chips |
| `item2Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `item3` | `E8E8ED` | `38383A` | `E8E8ED` | `38383A` | Neutral step 3, ink on it: card meshes and the app's own chips |
| `item3Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `item4` | `E5E5EA` | `3C3C3E` | `E5E5EA` | `3C3C3E` | Neutral step 4, ink on it: card meshes and the app's own chips |
| `item4Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `item5` | `E2E2E7` | `404042` | `E2E2E7` | `404042` | Neutral step 5, ink on it: card meshes and the app's own chips |
| `item5Text` | `1D1D1F` | `F5F5F7` | `000000` | `FFFFFF` | The ink: a place's glyph and words |
| `selection` | `E8E8ED` | `3A3A3C` | `E8E8ED` | `3A3A3C` | A step lighter than the well (light) / the well (dark): the place on show's selection |

Contrast these guarantee (each tested in `DesignTokenTests`), against every
surface in the Roles table:

| Kind | Tokens | Standard | Increase Contrast |
| --- | --- | --- | --- |
| Words | `ink`, `muted`, `accentText`, `starText`, `info`, `danger`, `successText`, every `collection[i].text` | 4.5:1 | 7:1 |
| Rings, symbols | `lineStrong`, `star`/`accentRing`, `ringStart`, `ringEnd`, `success`, `amber` | 3:1 | 4.5:1 |
| Fill + its words | `accent`/`onAccent` (7:1 in every variant), `highlight`/`onHighlight`, `danger`/`onDanger`, `floatingBar`/`onTray`, `raised`/`ink`, every `collection[i].fill`/`ink`, soft chips and their status words | 4.5:1 | 7:1 |
| Picked part on its well | `raised` on `sunken` | lighter, ΔE ≥ 6 | lighter, ΔE ≥ 6, plus a `lineStrong` edge |
| Fill + its glyph | `success`/`onSuccess` (a tick) | 3:1 | 4.5:1 |
| Hairline | `line` on `surface` | (decorative) | 3:1 |
| Hue | everything but red, green and their soft and on- tokens | CIE chroma ≤ 4, never 1.5 or more at a warm hue (20°–120°) | the same |

A new colour goes through the script, gets four values, and joins the right
list in `DesignTokenTests`.

## Dashboard vs Utility mode

From the design DNA. A screen declares which it is. Every screen sits on
the same page in both appearances, the grouped grey in light and the
near-black in dark, so moving between a dashboard and a utility screen
(Today to Inbox, Lists' Cards to its Tasks) never changes the ground. In
light both modes' cards are white too; in dark the modes differ in their
cards' layer.

```swift
OLScreen(identifier: "screen.working", mode: .dashboard) { topBar } content: { … }
```

| | Dashboard (`.dashboard`) | Utility (`.utility`, the default) |
| --- | --- | --- |
| Purpose | Monitoring, progress, a summary | Finding, managing, organising |
| Page | `OL.ground`: near-black `0E0E10` in dark, the grouped grey `F2F2F7` in light | `OL.canvas`: the same near-black `0E0E10` in dark, the same grouped grey `F2F2F7` in light |
| Card | `OL.card` (`1C1C1E` / white), one layer up, floating: no ring, no shadow in dark, a soft shadow in light | `OL.surface` (`2C2C2E` / white), two layers up, the card shadow, a 1 pt `line` ring in dark |
| Content | Cards (`OLCard`), hero figures, rings, sparklines, bars | Rows, grouped cards of rows, forms |
| Openlist screens | Working, Activity, a Today summary, any stats view | Lists, a list page, Inbox, Task detail, Find, Settings, Trash, Capture |

`OLScreen` sets `\.olSurfaceMode` for everything inside, so `olCard()` and
`OLCard(.plain)` draw the mode's card without being told. Sheets take
`.olSheet(mode:)`. Increase Contrast rings every card in both modes.
Card→row signals depth: a dashboard card that opens a list of rows pushes a
utility screen.

## The collection and screen identities

The honey palette's six analogous collection colours are six steps of one
neutral now, palest first, for sets the app defines. Each
`OLCollectionColor` has `fill` (a card's mesh, a chip; ink reads on it) and
`text` (words, glyphs, rings on any surface: the ink), plus `previous`/`next`
for a mesh's neighbours.

| Index | Fill light/dark | Text | Assigned to |
| --- | --- | --- | --- |
| 0 | `F2F2F7` / `2C2C2E` | the ink | nothing |
| 1 | `EFEFF4` / `303032` | the ink | Inbox |
| 2 | `ECECF1` / `343436` | the ink | Work |
| 3 | `E8E8ED` / `38383A` | the ink | Today |
| 4 | `E5E5EA` / `3C3C3E` | the ink | Find (iPad) |
| 5 | `E2E2E7` / `404042` | the ink | Lists |

`PhoneTab.identity` returns a screen's set: a place is known by its glyph
and name, not a colour, as a system tab bar keeps one tint. Its dashboard
cards, module labels and gradient cards take the same neutral, so a mesh
card is a soft modelling of greys under ink, not a hue. Never use a
collection colour for a list or label: those are the person's `ListAccent`,
drawn as chosen (`ListAccent.color`, or `OLColorPair.readable(accent.hex)`
when the colour must hold 4.5:1 as words on a surface).

## Type

Instrument Serif stays for screen titles (`OLTitle`, `OLFont.display`): the
skill's rounded-type rule covers figures, and a serif title is the app's
character ("Character: cover the nav bar — can you still tell what app this
is?"). Everything else is SF, and every figure that is a screen's subject is
SF Rounded.

Two faces and no third: times, timers, hour labels and counters are SF with
tabular digits (`.monospacedDigit()`), so a ticking figure keeps its width,
never SF Mono (the owner's call, round 5). Only what is monospaced on
purpose keeps that face: code spans in notes and keyboard keycaps. The
widgets and the Mac follow (`NX.digits`; `NX.mono` is for keycaps and code).

| Role | Signature | Size, weight | Scales | Use |
| --- | --- | --- | --- | --- |
| Hero figure | `OLFont.hero(size: CGFloat = OLFont.heroSize) -> Font`, or `.olHeroFont(size: = 60, maxSize: = 96)` | 60 bold rounded, tabular | `@ScaledMetric(relativeTo: .largeTitle)`, capped at 96 | The one number a dashboard is about |
| Stat | `OLFont.stat: Font` | `.largeTitle` (34) bold rounded, tabular | Dynamic Type | A stat card's figure |
| Small stat | `OLFont.statSmall: Font` | `.title2` (22) semibold rounded, tabular | Dynamic Type | A figure in a small card or row |
| Timer | `OLFont.timer(size: CGFloat = 52) -> Font` | 52 semibold rounded, tabular | caller's `@ScaledMetric`, capped (Working caps at 72) | Working's countdown; with `OLFont.timerTracking` |
| Unit | `OLFont.unit: Font` | `.footnote` (13) semibold, small caps | Dynamic Type | A figure's unit or a module's label, in `OL.muted` |

Prefer `OLHeroMetric` to setting these by hand: it pairs the figure with its
unit and label, rolls the digits and reads as one VoiceOver element. Existing
roles (`OLFont.display`, `rowTitle`, `meta`, `caps`, …) are unchanged.

## Metrics

`OLMetrics` now follows the design DNA's measurements:

| Constant | Value | Was |
| --- | --- | --- |
| `gutter` (screen edge) | 18 | 20 |
| `cardRadius` (every card, `olCard()` default) | 16 | 20 |
| `cardGap` (between stacked cards, `OLListGrid`) | 10 | 16 (grid 14) |
| `cardPadding` (inside `OLCard`) | 18 | new |
| `rowHeight` | 54 | new |
| `monogram` / `posterMonogram` | 44 / 120 | new |
| `posterAction` | 58 | new |

The skill's summary gives card padding as 18; the DNA's crawl measured 16–18
inside and 18 at the screen edge. `OLCard(padding:)` takes 16 where a card is
dense.

## Components

All in `OpenlistiOS/Design/`. Every one takes Dynamic Type, Reduce Motion
(through `OLStyle`), Increase Contrast (through the tokens) and
Differentiate Without Color where colour carries meaning.

### Cards

```swift
struct OLCard<Content: View>: View {
    enum Style: Hashable { case plain, material, gradient(OLCollectionColor), brand }
    init(_ style: Style = .plain, padding: CGFloat = OLMetrics.cardPadding, spacing: CGFloat = 8,
         @ViewBuilder content: () -> Content)
}
struct OLCardStack<Content: View>: View  // LazyVStack, 10 pt apart
struct OLCardGrid<Content: View>: View   // two flexible columns, 10 pt; one at accessibility sizes
struct OLModuleLabel: View { init(_ title: String, symbol: String? = nil, tint: Color = OL.muted) }
struct OLMeshFill: View {
    init(light: Color, base: Color, deep: Color)
    init(_ colour: OLCollectionColor)       // the colour between its neighbours
    static var brand: OLMeshFill            // two neutral steps
}
extension View {
    func olCard(radius: CGFloat = OLMetrics.cardRadius, fill: Color? = nil, shadow: OLShadow? = nil) -> some View
}
```

- `.plain` for most content: the mode's card.
- `.material` (`.regularMaterial`) only over a gradient or poster (glass on
  gradient); it goes opaque under Reduce Transparency by itself.
- `.gradient(colour)` for a card that is a set's identity (Fitness+ plan
  cards); `.brand` for the app's own moment (a weekly summary). Ink reads at
  every point of both meshes (tested at the blend between neighbours).
- A module's anatomy (Weather): `OLModuleLabel` → hero value → visualisation
  → one sentence saying what it means, in `OLFont.meta` `muted`.
- `olCard()` is the modifier the existing components use; its `fill` and
  `shadow` now default to the mode's.

Use cards where content is heterogeneous; keep rows (`OLTaskRow`,
`OLSettingsRow`) for homogeneous lists.

### Hero metric

```swift
struct OLHeroMetric: View {
    enum Scale: Hashable { case hero, stat, small }
    init(_ value: Int, unit: String? = nil, label: String? = nil, tint: Color = OL.ink,
         scale: Scale = .hero, alignment: HorizontalAlignment = .leading)
    init(_ text: String, value: Double, unit: String? = nil, label: String? = nil, tint: Color = OL.ink,
         scale: Scale = .hero, alignment: HorizontalAlignment = .leading)
}
```

A big rounded figure, its unit in small caps beside it and its label under
it, both `muted`. `.contentTransition(.numericText(value:))`, animated unless
motion is reduced. VoiceOver: label, then "847 min". Tint the figure
`OL.accentText` (or a screen's `identity.text`) on a dashboard, as Fitness
colours its values; leave it `ink` elsewhere. Use instead of
`LabeledContent` or a grey line of text for any metric.

### Ring, bar, sparkline, composition

```swift
struct OLProgressRing<Content: View>: View {
    init(value: Double, tint: Color? = nil, track: Color = OL.sunken, lineWidth: CGFloat = 10,
         @ViewBuilder content: () -> Content)
}
extension OLProgressRing where Content == EmptyView {
    init(value: Double, tint: Color? = nil, track: Color = OL.sunken, lineWidth: CGFloat = 10)
}
struct OLProgressBar: View  // value:, tint: = OL.accentRing, track:, height: = 4, turnsGreenWhenFull: = true
struct OLSparkline: View { init(_ values: [Double], label: String, tint: Color = OL.accentText) }
struct OLCompositionBar: View {
    struct Segment: Identifiable { init(_ label: String, value: Double, color: Color) }
    init(_ segments: [Segment], label: String, showsLegend: Bool = true)
}
```

- **Ring**: with no `tint`, the arc wears `OL.ringColors` (a step off the
  ink → the ink) spread along the arc drawn. Give a `tint` only for a state (a paused
  session's `OL.lineStrong`). Working still passes `tint: OL.accent`; drop it
  to get the gradient. `value: 0` is the empty-ring skeleton.
- **Bar**: default fill is now `OL.accentRing` (3:1 on its track's surface).
- **Sparkline** (Swift Charts): line, fading area, last point marked, no axes,
  height 44 scaled with Dynamic Type (max 88). VoiceOver reads "From 35 to
  140, highest 140" and offers the audio graph (`AXChartDescriptor`). Put it
  in the card beside its figure: the preview is the data.
- **Composition bar**: one bar of parts 2 pt apart with a legend of name and
  share. Colour segments with `OL.collection[i].text` (they hold contrast on
  every surface). With Differentiate Without Color on, the bar grows and each
  part and its legend entry wear a shape (circle, square, triangle, …), and
  the legend shows even if hidden.

### Buttons

```swift
extension View { func olPrimaryButton(block: Bool = false) -> some View }
struct OLOutlineButtonStyle: ButtonStyle   // .buttonStyle(.olOutline(block: Bool = false))
struct OLDestructiveAction: View {
    init(_ title: String, symbol: String? = nil, identifier: String? = nil, action: @escaping () -> Void)
}
```

The DNA's hierarchy:

1. **Primary**: `Button("Start working") {}.olPrimaryButton(block: true)`:
   the system's `.borderedProminent`, `.controlSize(.large)`, capsule, tinted
   `OL.accent` with white words. One per screen.
2. **Secondary**: `.buttonStyle(.olOutline())`: `accentText` words, a 1.5 pt
   `accentRing` capsule, no fill, 50 high.
3. **Tertiary**: `.buttonStyle(.olLink())` (unchanged): words in `accentText`.
4. **Destructive**: `OLDestructiveAction("Delete list") { … }`: set apart by
   position, not colour. Last on the screen, alone in its own card 32 pt
   below the rest, words in ink, `role: .destructive` for VoiceOver. Keep
   `.ol(.danger)` only for a hold-to-confirm that must look dangerous
   (emptying Trash).

The existing `.ol(kind, size:, block:, glows:)` capsules remain for compact
buttons inside cards and sheets; `.primary` is the ink.

### Pill toggle

```swift
struct OLPillToggle: View {
    init(_ title: String, isOn: Binding<Bool>, offLabel: String = "Off", onLabel: String = "On")
}
extension View { func olToggle() -> some View }  // a native switch tinted OL.controlTint
```

The skill swaps `Toggle` in a section for a pill or segment. `OLPillToggle`
is "Off | On" with the picked part raised (on: `accent` with white words;
off: `raised` with ink; the picked part's words bold). It is a `Toggle` to VoiceOver and Voice Control
(`.accessibilityRepresentation`), so put the accessibility identifier on the
pill as you would on the `Toggle` it replaces. No UI test drives one yet:
when you swap a tested `Toggle`, check the test still finds it as a switch.
Each part is a 44 pt target; the selection haptic plays through
`olFeedback` (honours the Haptics setting); Differentiate Without Color adds
a tick to the picked part. Settings and Task detail still use
`Toggle(...).olToggle()`; swapping them is the feature sessions' job.

### Skeleton empty state

```swift
struct OLSkeletonState: View {
    enum Kind: Hashable { case ring, chart, rows(Int), cards(Int) }
    init(_ kind: Kind, title: String, message: String? = nil, actionTitle: String? = nil,
         action: (() -> Void)? = nil)
}
```

Shows the shape the content will take (an empty ring with a dotted guide,
chart axes with dotted guide lines, ghost rows, dashed ghost cards), then a
title, a line and an outline-button action. Ghosts are still (no shimmer:
this is empty, not loading) and hidden from VoiceOver. Use on dashboards and
anywhere the visualisation is the subject; `OLEmptyState` (disc, serif title)
stays for list-like screens such as "Today is clear", and `OLLoadingState`
for loading.

### Entity poster (the Contacts technique)

```swift
struct OLPosterBackground: View {
    init(accent: UInt32, height: CGFloat? = nil)
    static func tones(_ accent: UInt32) -> [OLColorPair]   // deepest, palest, between
}
struct OLGlassMonogram: View {
    init(_ text: String, accent: UInt32? = nil, size: CGFloat = OLMetrics.posterMonogram)
    init(symbol: String, accent: UInt32? = nil, size: CGFloat = OLMetrics.posterMonogram)
}
struct OLGlassAction: View {
    init(_ title: String, symbol: String, identifier: String? = nil, action: @escaping () -> Void)
}
extension OLColorPair {
    static func posterTone(_ hex: UInt32, tier: Int) -> OLColorPair
    static func readable(_ hex: UInt32) -> OLColorPair
}
```

For a thing with its own colour (a list's `ListAccent.hex`), the screen
becomes the thing: `OLPosterBackground` is a mesh of three tones of the
colour, extending behind the top bar (`.ignoresSafeArea()` is built in; put
it in the page's `.background`). The tones are the generator's three
collection tiers at the colour's hue, scaled by its saturation (graphite stays
grey), each walked until ink reads at 4.5:1 (7:1), so the title, glass cards
(`OLCard(.material)`) and `OLGlassAction`s can sit anywhere on it.
`OLGlassMonogram` is the glass avatar: the palest tone inside (or a regular
material), an `.ultraThinMaterial` border, an emoji, initials or symbol in
ink; 120 on a poster, 44 in a row. Edit mode keeps the poster (the skill:
edit mode preserves beauty).

### Restyled chrome

- **Dock**: Liquid Glass capsule as before; the tab on show draws its icon
  and label in `OL.accentText` on `OL.selectionWash`, the others in
  `OL.muted`; the Inbox badge is `OL.accent` with `OL.onAccent` digits, as in
  the iPad sidebar and on the Mac.
- **The +**: glass tinted `OL.accent` (the ink), its plus in `OL.onAccent`.
- **Tray**: a card in the other appearance's colours, so it stands off any
  page: a neutral dark with white words over a light page, the paper with
  ink over a dark one, with a hairline edge (stronger under Increase
  Contrast), its Undo, 16 pt corners; the drain is one ink for every message, and a
  failure says so with its glyph. At accessibility sizes the quoted task
  takes one line and Undo its own full-width line. On iPad it sits over
  the column it acts on.
- **Bulk bar** (Select's actions): `OL.floatingBar` capsule, white icons.
- **Sheets**: `.olSheet(grabber:mode:)`: the mode's card, 28 pt corners.
- **Chips, segmented controls, checkboxes, rows** take the new tokens
  automatically (on-chips and the selected checkbox are the ink; done ticks
  use `onSuccess`).
- **Segmented controls** (`OLSegmented`, `OLViewPicker` for Lists' Cards and
  Tasks and Triage's Inbox and No date, `OLViewToggle`, the pill's parts):
  the picked part is `OLPickedPart`, a `raised` capsule lighter than the
  `sunken` track in both appearances (a card's `surface` sat darker than the
  track in dark, so the choice read as grey on grey), its label bold ink,
  the rest medium `muted`; with Increase Contrast it also takes a 1.5 pt
  `lineStrong` edge.
- **iPad shell** (`PadWorkspace`): the sidebar's places are Today, Inbox,
  Lists, Work, Find, Settings and each list. A list, Find or Settings at the
  bottom of the detail's stack is the place lit in the sidebar, so its page
  drops its way back (`OLSidebarTopBar` through `OLTopBar`); Settings is
  such a place, its page in the detail column with a serif title in place
  of the phone sheet's eyebrow and Done. Triage is the Inbox's page in the
  detail column rather than a cover over the sidebar. Capture is a 480 pt
  popover hanging from under the toolbar's +, clear of the sidebar and above
  the keyboard, anchored on the workspace itself so a route or a link can
  open it before any toolbar is drawn. Narrower windows without the sidebar
  keep the phone's sheets and covers; `PhoneNavigator`
  `layoutChanged(usesSidebar:)` moves Settings and Triage between the two.
- **Tray over a screen's own bar** (Task detail's, Select's, Triage's,
  Working's `OLActionDock`): each dock reports its height
  (`olActionDockHeight`), and the tray sits 12 pt above the tallest, so at
  accessibility sizes it never covers the decisions; in a cover it keeps
  the page's measure (`OLMetrics.paperWidth`) on an iPad.

### Colour maths

`OLColorMath` (SharediOS, nonisolated) is the script's maths for colours that
only exist at run time: `luminance`, `contrast`, `hsl`/`hsb` and back,
`walk(_:darker:until:)`, `readable(_:darker:on:ratio:)`,
`under(_:words:ratio:)`, `mix`, `lab`/`deltaE` and `washTop`. A test checks
it lands on the script's values.

### A list's wash

```swift
enum OLListTint {
    static func washPair(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> OLColorPair
    static func wash(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> Color
    static func stops(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> [Gradient.Stop]
}
```

A list's colour may stay as a faint wash at the top of its card, its page
and a triage card: a tint, never a fill, and never muddy in dark (the
owner's call, round 5). Its strength is derived, not picked
(`OLColorMath.washTop`, the script's `wash_top`; `--washes` prints every
list colour's):

- **Light:** the colour mixed into the card or page until it's ΔE 6 from it,
  about the step from the grouped grey to a white card, stopping sooner if
  it would grow darker than a well, so every word that reads on a well
  (`muted`, `danger`) reads on it. Every colour sits the same distance from
  what's beneath, so amber is as faint as violet (a fixed 10% put violet at
  ΔE 10.5 and amber at 8).
- **Dark:** ΔE 5, and the mix is walked back down to the card's or page's
  own lightness at its hue and saturation, the design's one move. Mixing a
  colour into a dark grey lifts it into a grey haze, and a warm one into
  brown: the mud. Kept at the ground's lightness, the wash adds only the
  list's hue.
- **A grey list stays grey:** graphite never gets that far, and in dark
  barely shows.
- **Increase Contrast** keeps the same wash: the words on it already reach
  7:1.

Pass the surface it lies on, `OL.Pair.surface` for a card and
`OL.Pair.canvas` for a page, and draw `LinearGradient(stops:
OLListTint.stops(hex, over:), startPoint: .top, endPoint: .bottom)`: the
wash at its strongest, about half by 40%, a fifth by 75%, gone at the foot.
A page's flat part above its top (the overscroll) is `OLListTint.wash`.
The Mac's cards take the same derivation over its `NX.card`
(`NXListTone.wash`, `washStops`), and its list tile the same well
(`NX.tile`).

## Component swaps (the skill's quick reference, in Openlist terms)

| Reflex | Reach for |
| --- | --- |
| `List` + `ForEach` for heterogeneous content | `ScrollView` (`OLScreen`) + `OLCardStack` / `OLCardGrid` of `OLCard`s |
| `Form` + `Section` | `OLScreen` + `OLCard(.material)` or `OLCard` groups (`GroupBox`-like) |
| `LabeledContent` for a metric | `OLHeroMetric` |
| `ProgressView` for progress | `OLProgressRing` / `OLProgressBar` (`ProgressView` stays for indeterminate loading: `OLLoadingState`) |
| `Button("Label")` | `.olPrimaryButton()`, `.olOutline()`, `.olLink()` |
| `Toggle` in a section | `OLPillToggle` or `OLSegmented` |
| `.system(size:)` for text | A text style with `.fontDesign(.rounded)`: `OLFont.stat`, `statSmall`; `.olHeroFont()` only for the hero |
| Default `List` background | `OL.ground`/`canvas` by mode, `OLMeshFill`, `.regularMaterial`, `OLPosterBackground` |

iOS 18+ APIs the skill names, and where they are used or belong:
`MeshGradient` (`OLMeshFill`, posters), `Canvas` (skeleton chart),
`.containerRelativeFrame` and `.scrollTargetBehavior(.paging)` (a feature's
horizontal card carousels), `.scrollTransition` and `.visualEffect` (card
entrances: wrap in `OLStyle.reduceMotion`), `TimelineView` (live figures such
as Working's countdown), `UnevenRoundedRectangle` (a card joined to a band).

## Accessibility contract

Non-negotiable, and what the components already do:

- Every token has light, dark, and Increase Contrast light and dark values;
  words 4.5:1 (7:1), rings 3:1 (4.5:1), tested.
- Dynamic Type: text styles everywhere; custom sizes through `@ScaledMetric`
  with a cap (`heroMaxSize`, the sparkline's 88); one column at
  accessibility sizes (`OLCardGrid`, `OLListGrid`).
- Reduce Motion: animate through `OLStyle` (`style.animation(_:)`,
  `olAnimation`); nothing drifts or shimmers. Symbol effects (a tab's bounce,
  a glyph's replace) are removed at the root and on every sheet, cover and
  popover it presents, so they need no check of their own.
- Differentiate Without Color: shapes in `OLCompositionBar`, a tick on the
  picked pill, priority rings dash; never let a collection colour be the only
  cue.
- Reduce Transparency: materials go opaque; the dock already falls back to
  `surface`.
- Accessibility identifiers used by UI tests are unchanged by this
  foundation (`dock.*`, `dock.capture`, `tray`, `tray.action`, `screen.*`,
  `list.icon`, …). Keep them when swapping a control: `OLPillToggle` takes
  its identifier like the `Toggle` it replaces.
- Figures read as one element ("Focus this week, 847 min"); decorative
  meshes, ghosts and glass rims are hidden.
- Give an accessibility identifier to exactly one element. On a `Label`, an
  `HStack` or anything else with children, make it one element first
  (`.accessibilityElement(children: .ignore)` plus a label, or `.combine`):
  otherwise each child carries the identifier and a UI test's `firstMatch`
  picks whichever sorts first, which a fraction of a point of layout change
  can flip. This foundation's new metrics did exactly that to Capture's
  "Added … to Inbox" line (its tick, read as "Selected", took the
  identifier); `CaptureScreen` now makes that line one element.

## Changed under existing APIs

Feature screens inherit these without code changes:

- Colours: the accent is the ink (`1D1D1F` light, `F5F5F7` dark); surfaces
  are white and Apple's system greys, a neutral near-black in dark; danger
  and success keep the honey palette's red and green; `info`, `highlight`
  and `amber` are neutral; `star` is the ink.
- `OLMetrics.gutter` 18, `cardRadius` 16, `cardGap` 10; `olCard()` radius 16
  and mode-aware fill and shadow; `OLListGrid` 10 pt apart.
- `OLFont.stat` and `OLFont.timer` are rounded (bold and semibold).
- `OLProgressRing`'s `tint` is optional (gradient when nil);
  `OLProgressBar`'s default tint is `accentRing`.
- Tray and bulk bar are `OL.floatingBar`; the dock's tab on show, like the iPad sidebar's
  row, wears the one `OL.selectionWash`.
- `OLIconButton(kind: .success)` and done ticks draw in `onSuccess`.

Not done here, for the feature sessions: choosing each screen's mode,
swapping `Toggle`s for `OLPillToggle`, rebuilding Working/Activity/Today
around cards and hero figures, list-page posters, and the widgets' and Live
Activity's own redesign (they compile and take the new token values; the Live
Activity's background is still a hard-coded `0x151417`).
