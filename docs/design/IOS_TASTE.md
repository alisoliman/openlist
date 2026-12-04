# iOS taste: the iPhone and iPad design foundation

The shared design API for Openlist's iPhone and iPad app after applying the
`ios-taste` skill (`.claude/skills/ios-taste/`) literally. Feature sessions
redesigning screens in `OpenlistiOS/Features/` should need nothing but this
file. It replaces the monochrome "ink on paper" look of
[`TASTE.md`](TASTE.md) and parts of the HIG pass in
[`APPLE_DESIGN_REVIEW.md`](../APPLE_DESIGN_REVIEW.md) on iPhone and iPad; the
Mac app is unchanged.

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

## The seed: 38°

```sh
python3 .claude/skills/ios-taste/scripts/generate_palette.py --seed 38 --mode both --items 6 --app Openlist
```

The skill puts productivity in the golden band, 30–60°. The generator darkens
the primary until white words read on it at 4.5:1, so every seed's primary
lands at about L\* 47–50, and at that lightness the hue decides whether a
gold reads as gold. Measured in CIE LCh for each candidate seed:

| Seed | Primary LCh hue | Reads as |
| --- | --- | --- |
| 30–34 | 67–73° | copper, terracotta (the cream + terracotta + serif "AI default") |
| 36 | 76° | caramel |
| **38** | **79°** (light primary 80°) | **honey / goldenrod** |
| 40 | 82° | gold, edging to brass |
| 42–44 | 85–87° | mustard, turning khaki |
| 46–60 | 90–104° | khaki, olive |

38 is goldenrod's own hue and the seed furthest from both failure modes:
9° from copper, 6° from the point where a dark yellow turns olive. Six
collection items cover the app's own sets (the dock's four screens with two
spare, Today's sections, dashboard cards).

One cost of any golden seed: the generator's semantic `warning` (#e6a31a,
medium priority's amber) sits at 40°, beside the brand. Medium priority must
keep its non-colour cue (the dashed ring under Differentiate Without Color),
and nothing amber should mean "brand".

## How tokens are derived

Never pick a colour by hand. `docs/design/ios-taste/derive_tokens.py` imports
the skill's generator, takes its `Palette`, and derives every `OL.Pair`:

- **Surfaces are the palette's own.** The dark layers it lacks (a utility card,
  a well, a hairline) step up in brightness at the card's hue and saturation
  by the palette's own layer step: the CIE76 distance from `Palette.surface`
  to `Palette.cardBackground`.
- **Contrast is reached by walking lightness.** A colour that words or rings
  must read against moves its HSL lightness, at its own hue and saturation,
  in 0.5% steps until the ratio holds against every surface it can sit on
  (ground, card, canvas, surface, sunken, accentSoft): darker in light mode,
  lighter in dark. A colour that already meets it stays as the palette has it.
- **Increase Contrast continues the same walk** from the standard value to
  the stricter ratio: 7:1 for words, 4.5:1 for rings and symbols, 3:1 for
  hairlines against a card. Hue never changes (tested to within a byte's
  rounding).
- **Fills carry their words.** A fill walks until its words reach 4.5:1 (7:1):
  white on the accent and highlight, ink on the collection's fills. The dark
  accent walks on to 7:1 in both contrasts: on a near-black page a mid-tone
  gold reads lighter than it measures, and white on it at a bare 4.5:1 looked
  faint, so dark's filled buttons, the + and on-states are a bronze.
- **Soft chips** (`dangerSoft`, `successSoft`) are the status hue at a well's
  luminance, so words read on them as on the well.

To change anything, change the seed or the script, then:

```sh
python3 docs/design/ios-taste/derive_tokens.py            # Swift literals for OL.Pair
python3 docs/design/ios-taste/derive_tokens.py --report   # each token's worst contrast
python3 docs/design/ios-taste/derive_tokens.py --markdown # the table below
python3 docs/design/ios-taste/derive_tokens.py --palette  # the enum Palette for OLPalette.swift
```

and paste. `DesignTokenTests` fails if a token loses contrast, a variant, its
hue, or its link to the palette.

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
| Picked part | `raised` | The picked segment, view or pill part on a well (`OLPickedPart`): lighter than the well in both appearances |
| Lines | `line` (hairline), `lineStrong` (open checkbox, 3:1) | Separators, edges |
| Words | `ink`, `muted` | Body and secondary text (`muted` is the "whisper") |
| Brand (30%) | `accent` (fill), `onAccent`, `accentText` (words), `accentRing` (rings, bars, symbols), `accentSoft` (selection), `controlTint` | Primary actions, the +, on-states, links, brand figures, rings |
| Highlight (10%) | `highlight`, `onHighlight`, `info` | Badges, highlights, low priority |
| Status | `danger`/`onDanger`/`dangerSoft`, `success`/`onSuccess`/`successText`/`successSoft`, `amber` | Late, destructive hold, done, medium priority |
| Star | `star`, `starText` | The star: the brand's own gold |
| Floating bars | `floatingBar`, `onTray` | Select's bar: a warm dark in both appearances, never the page's near-black. The tray draws in the other appearance's colours instead (see Restyled chrome); `tray` is kept only for the gallery |
| Rings | `OL.ringColors` (`ringStart`, `star`, `ringEnd`) | A ring's gradient: amber → honey → gold |
| Heatmap | `OL.heat(level)` (uses `heatEmpty`) | Activity's squares |
| Collection | `OL.collection[0…5]` (`fill`, `text`) | The app's own sets: screens, sections, dashboard cards |

`accent` is a fill for white words; never draw words or thin rings in it on a
surface (in dark it is only 2.2:1 on the page). Words in the brand are
`accentText`; rings, bars and glyphs are `accentRing`.

### Values

| Token | Light | Dark | Increased light | Increased dark | From |
| --- | --- | --- | --- | --- | --- |
| `ground` | `FCFBF7` | `141413` | `FCFBF7` | `141413` | Palette.lightSurface / Palette.surface: a dashboard's page |
| `card` | `F7F4ED` | `24221F` | `F7F4ED` | `24221F` | Palette.lightCardBackground / Palette.cardBackground: a dashboard's card |
| `canvas` | `F7F4ED` | `141413` | `F7F4ED` | `141413` | Palette.lightCardBackground / Palette.surface: a utility page (the dashboard's ground in dark) |
| `surface` | `FCFBF7` | `35322D` | `FCFBF7` | `35322D` | Palette.lightSurface / cardBackground one layer up: a utility card, row or sheet |
| `sunken` | `E6DDCF` | `46423B` | `E6DDCF` | `46423B` | Palette.lightSecondary / one more layer up: wells, chips, tracks, bands |
| `accentSoft` | `E6DDCF` | `3F3A31` | `E6DDCF` | `3F3A31` | Palette.lightSecondary / Palette.secondary darkened until textSecondary reads at 4.5:1 |
| `line` | `E6DDCF` | `58534A` | `AB8D5F` | `827A6D` | Palette.lightSecondary / one layer above a well; 3:1 on a card with Increase Contrast |
| `lineStrong` | `967A4E` | `968C78` | `745F3D` | `B5AEA0` | Palette.lightSecondary / Palette.secondary at 3:1: an open checkbox's ring |
| `ink` | `1A1A1A` | `FFFFFF` | `1A1A1A` | `FFFFFF` | Palette.lightTextPrimary / Palette.textPrimary |
| `muted` | `626262` | `AEAEAE` | `464646` | `D8D8D8` | Palette.lightTextSecondary / Palette.textSecondary at 4.5:1 |
| `raised` | `FCFBF7` | `6B655A` | `FCFBF7` | `5D584E` | Palette.lightSurface / two layers above a well, ink at 4.5:1 (7:1): the picked part on a well |
| `accent` | `8C6B31` | `715422` | `6E5426` | `715422` | Palette.lightPrimary / Palette.primary under white words (7:1 in dark): filled buttons, the +, on-states |
| `onAccent` | `FFFFFF` | `FFFFFF` | `FFFFFF` | `FFFFFF` | Palette.textPrimary: words on the accent |
| `accentText` | `795D2A` | `D0A963` | `57431E` | `E9D6B5` | Palette.lightPrimary / Palette.primary at 4.5:1: links, the tab on show, brand figures |
| `controlTint` | `8C6B31` | `715422` | `6E5426` | `715422` | The accent: a native switch's or slider's on-state |
| `star` | `8C6B31` | `B38636` | `795D2A` | `D0A963` | Palette.lightPrimary / Palette.primary at 3:1: the star |
| `starText` | `795D2A` | `D0A963` | `57431E` | `E9D6B5` | The accent text: Starred |
| `highlight` | `3E7F89` | `2A7F8C` | `2F6068` | `20616B` | Palette.lightAccent / Palette.accent under white words: badges, highlights |
| `onHighlight` | `FFFFFF` | `FFFFFF` | `FFFFFF` | `FFFFFF` | Palette.textPrimary: words on the highlight |
| `info` | `346A72` | `57BDCD` | `254B51` | `B1E1E8` | Palette.lightAccent / Palette.accent at 4.5:1: low priority, highlighted words |
| `danger` | `BC2626` | `EB9A9A` | `871B1B` | `F6D1D1` | Palette.error at 4.5:1, on its soft chip too |
| `dangerSoft` | `F7D7D7` | `821A1A` | `F7D7D7` | `821A1A` | Palette.error at a well's lightness |
| `onDanger` | `FFFFFF` | `831A1A` | `FFFFFF` | `831A1A` | White in light mode; Palette.error darkened under the light danger in dark |
| `success` | `318E51` | `3EB265` | `266E3F` | `55C47A` | Palette.success at 3:1: a done tick |
| `onSuccess` | `FFFFFF` | `153D22` | `FFFFFF` | `0F2A18` | White in light mode; Palette.success darkened on the light success in dark: Done's tick |
| `successText` | `266E3E` | `55C47A` | `1B4E2C` | `B4E5C4` | Palette.success at 4.5:1, on its soft chip too |
| `successSoft` | `BEE8CD` | `1A4C2B` | `BEE8CD` | `1A4C2B` | Palette.success at a well's lightness |
| `amber` | `A47415` | `E6AC39` | `805A10` | `E6AC39` | Palette.warning at 3:1: medium priority |
| `tray` | `141413` | `46423B` | `141413` | `46423B` | Palette.surface / a dark well: the tray and the bulk bar |
| `onTray` | `FFFFFF` | `FFFFFF` | `FFFFFF` | `FFFFFF` | Palette.textPrimary: words on the tray |
| `floatingBar` | `35322D` | `46423B` | `24221F` | `58534A` | The dark mode's utility card in light, its well in dark; with Increase Contrast a layer further from the page: the tray and Select's bar, white words at 7:1 |
| `ringStart` | `AB7131` | `B28555` | `855826` | `C9AA88` | Palette.lightItem2 / Palette.item2 at 3:1: a ring's start |
| `ringEnd` | `947B31` | `A78B32` | `736026` | `CAAC4D` | Palette.lightItem3 / Palette.item3 at 3:1: a ring's end |
| `warmShadow` | `141413` | `141413` | `141413` | `141413` | Palette.surface: the light mode's shadows |
| `heatEmpty` | `E6DDCF` | `58534A` | `D0C8BB` | `6B655A` | A heatmap's empty day: a well, a layer apart with Increase Contrast |
| `item0` | `D17873` | `8C302A` | `DA928E` | `8C302A` | Palette.lightItem0 / Palette.item0 under ink: card and poster fills |
| `item0Text` | `A93E38` | `E19E9A` | `792C28` | `F1D1CF` | Palette.lightItem0 / Palette.item0 at 4.5:1: the set's glyphs, words and rings |
| `item1` | `F2D0C2` | `946A59` | `F2D0C2` | `715144` | Palette.lightItem1 / Palette.item1 under ink: card and poster fills |
| `item1Text` | `A04722` | `C5A99E` | `723218` | `E4D6D1` | Palette.lightItem1 / Palette.item1 at 4.5:1: the set's glyphs, words and rings |
| `item2` | `E0BB92` | `946D43` | `E0BB92` | `715333` | Palette.lightItem2 / Palette.item2 under ink: card and poster fills |
| `item2Text` | `855826` | `C8A986` | `5F3F1B` | `E5D6C5` | Palette.lightItem2 / Palette.item2 at 4.5:1: the set's glyphs, words and rings |
| `item3` | `D1B973` | `8C742A` | `D1B973` | `69571F` | Palette.lightItem3 / Palette.item3 under ink: card and poster fills |
| `item3Text` | `736026` | `CAAC4F` | `52451B` | `E6D8AD` | Palette.lightItem3 / Palette.item3 at 4.5:1: the set's glyphs, words and rings |
| `item4` | `F2F1C2` | `757446` | `F2F1C2` | `5B5B37` | Palette.lightItem4 / Palette.item4 under ink: card and poster fills |
| `item4Text` | `676516` | `B2B17E` | `4A4810` | `DADAC1` | Palette.lightItem4 / Palette.item4 at 4.5:1: the set's glyphs, words and rings |
| `item5` | `D0E092` | `6C7A37` | `D0E092` | `525C2A` | Palette.lightItem5 / Palette.item5 under ink: card and poster fills |
| `item5Text` | `58671D` | `A5B760` | `3E4915` | `D5DDB4` | Palette.lightItem5 / Palette.item5 at 4.5:1: the set's glyphs, words and rings |

Contrast these guarantee (each tested in `DesignTokenTests`), against every
surface in the Roles table:

| Kind | Tokens | Standard | Increase Contrast |
| --- | --- | --- | --- |
| Words | `ink`, `muted`, `accentText`, `starText`, `info`, `danger`, `successText`, every `collection[i].text` | 4.5:1 | 7:1 |
| Rings, symbols | `lineStrong`, `star`/`accentRing`, `ringStart`, `ringEnd`, `success`, `amber` | 3:1 | 4.5:1 |
| Fill + its words | `accent`/`onAccent` (7:1 in dark), `highlight`/`onHighlight`, `danger`/`onDanger`, `floatingBar`/`onTray`, `raised`/`ink`, every `collection[i].fill`/`ink`, soft chips and their status words | 4.5:1 | 7:1 |
| Picked part on its well | `raised` on `sunken` | lighter, ΔE ≥ 6 | lighter, ΔE ≥ 6, plus a `lineStrong` edge |
| Fill + its glyph | `success`/`onSuccess` (a tick) | 3:1 | 4.5:1 |
| Hairline | `line` on `surface` | (decorative) | 3:1 |

A new colour goes through the script, gets four values, and joins the right
list in `DesignTokenTests`.

## Dashboard vs Utility mode

From the design DNA. A screen declares which it is. In dark every screen
sits on the same near-black page, so moving between a dashboard and a
utility screen (Today to Inbox, Lists' Cards to its Tasks) never changes the
ground; the modes differ in their cards.

```swift
OLScreen(identifier: "screen.working", mode: .dashboard) { topBar } content: { … }
```

| | Dashboard (`.dashboard`) | Utility (`.utility`, the default) |
| --- | --- | --- |
| Purpose | Monitoring, progress, a summary | Finding, managing, organising |
| Page | `OL.ground`: near-black `141413` in dark, `FCFBF7` in light | `OL.canvas`: the same near-black `141413` in dark, the cream `F7F4ED` in light |
| Card | `OL.card` (`24221F` / `F7F4ED`), one layer up, floating: no ring, no shadow in dark, a soft shadow in light | `OL.surface` (`35322D` / `FCFBF7`), two layers up, the card shadow, a 1 pt `line` ring in dark |
| Content | Cards (`OLCard`), hero figures, rings, sparklines, bars | Rows, grouped cards of rows, forms |
| Openlist screens | Working, Activity, a Today summary, any stats view | Lists, a list page, Inbox, Task detail, Find, Settings, Trash, Capture |

`OLScreen` sets `\.olSurfaceMode` for everything inside, so `olCard()` and
`OLCard(.plain)` draw the mode's card without being told. Sheets take
`.olSheet(mode:)`. Increase Contrast rings every card in both modes.
Card→row signals depth: a dashboard card that opens a list of rows pushes a
utility screen.

## The analogous collection and screen identities

The palette's six collection colours, in hue order, for sets the app
defines. Each `OLCollectionColor` has `fill` (cards, posters, a gradient;
ink reads on it) and `text` (words, glyphs, rings, bar segments on any
surface), plus `previous`/`next` for gradients.

| Index | Hue | Fill light/dark | Text light/dark | Assigned to |
| --- | --- | --- | --- | --- |
| 0 | 3° brick | `D17873` / `8C302A` | `A93E38` / `E19E9A` | nothing: beside danger's red; never for a set where red could read as late |
| 1 | 17° copper | `F2D0C2` / `946A59` | `A04722` / `C5A99E` | Inbox |
| 2 | 31° amber | `E0BB92` / `946D43` | `855826` / `C8A986` | Work |
| 3 | 45° gold | `D1B973` / `8C742A` | `736026` / `CAAC4F` | Today |
| 4 | 59° straw | `F2F1C2` / `757446` | `676516` / `B2B17E` | spare |
| 5 | 73° olive | `D0E092` / `6C7A37` | `58671D` / `A5B760` | Lists |

`PhoneTab.identity` returns a screen's colour: the dock draws the tab on show
in `identity.text`; use the same colour for that screen's dashboard cards,
module labels and gradient cards so a screen is recognisable with its title
covered. For other sets (Today's sections, Activity's figures, a dashboard's
modules), take adjacent indices in order so neighbours stay in key, keep 0
away from anything time-critical, and never use a collection colour for a
list or label: those are the person's `ListAccent`, drawn as chosen
(`ListAccent.color`, or `OLColorPair.readable(accent.hex)` when the colour
must hold 4.5:1 as words on a surface).

## Type

Instrument Serif stays for screen titles (`OLTitle`, `OLFont.display`): the
skill's rounded-type rule covers figures, and a serif title is the app's
character ("Character: cover the nav bar — can you still tell what app this
is?"). Everything else is SF, and every figure that is a screen's subject is
SF Rounded.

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
    static var brand: OLMeshFill            // amber into gold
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

- **Ring**: with no `tint`, the arc wears `OL.ringColors` (amber → honey →
  gold) spread along the arc drawn. Give a `tint` only for a state (a paused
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
buttons inside cards and sheets; `.primary` is now gold.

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
- **The +**: glass tinted `OL.accent` (honey), white plus.
- **Tray**: a card in the other appearance's colours, so it stands off any
  page: the warm dark with white words over a light page, the paper with
  ink over a dark one, with a hairline edge (stronger under Increase
  Contrast), its Undo, 16 pt corners; the drain is one honey for every message, and a
  failure says so with its glyph. At accessibility sizes the quoted task
  takes one line and Undo its own full-width line. On iPad it sits over
  the column it acts on.
- **Bulk bar** (Select's actions): `OL.floatingBar` capsule, white icons.
- **Sheets**: `.olSheet(grabber:mode:)`: the mode's card, 28 pt corners.
- **Chips, segmented controls, checkboxes, rows** take the new tokens
  automatically (on-chips and the selected checkbox are honey; done ticks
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
`under(_:words:ratio:)`. A test checks it lands on the script's values.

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

- Colours: the accent is honey (`8C6B31` light, a bronze `715422` in dark) instead of
  ink; surfaces are warm-tinted palette values; `ink` is `1A1A1A`/white;
  danger, success and amber come from the palette's semantic colours; `info`
  (low priority) is the palette's teal; `star` is the brand's gold.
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
