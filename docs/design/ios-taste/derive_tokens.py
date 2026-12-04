#!/usr/bin/env python3
"""
Derives the iPhone's colour tokens (`OL.Pair` in SharediOS/OLTokens.swift)
from the ios-taste palette, so no token is picked by hand.

    python3 docs/design/ios-taste/derive_tokens.py            # the Swift literals
    python3 docs/design/ios-taste/derive_tokens.py --report   # each token's contrast

The palette is the skill's generator's output for SEED and ITEMS, the same
`enum Palette` that SharediOS/OLPalette.swift holds verbatim. From it:

- Surfaces are the palette's own surfaces. The dark layers the palette lacks
  (a utility card, a well) step up in brightness at the card's hue and
  saturation by the palette's own layer step: the CIE76 distance from
  `Palette.surface` to `Palette.cardBackground`.
- A colour that words, rings or a fill's words must read against moves its HSL
  lightness, at its own hue and saturation, in 0.5% steps until the ratio is
  met against every background it can sit on: darker in light mode, lighter
  in dark. A colour that already meets it stays as the palette has it.
- Increase Contrast continues the same walk from the standard value to the
  stricter ratio: 7:1 for words, 4.5:1 for rings and symbols, 3:1 for
  hairlines.
"""

import argparse
import colorsys
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / ".claude/skills/ios-taste/scripts"))
from generate_palette import generate_palette  # noqa: E402

SEED = int(__import__("os").environ.get("OL_SEED", 38))
ITEMS = 6

TEXT, TEXT_IC = 4.5, 7.0
GRAPHIC, GRAPHIC_IC = 3.0, 4.5
HAIRLINE_IC = 3.0
STEP = 0.005


# MARK: colour maths

def to_hex(r, g, b):
    return (round(r * 255) << 16) | (round(g * 255) << 8) | round(b * 255)


def rgb(hex_):
    return ((hex_ >> 16) & 0xFF) / 255, ((hex_ >> 8) & 0xFF) / 255, (hex_ & 0xFF) / 255


def hsb(h, s, b):
    return to_hex(*colorsys.hsv_to_rgb(h % 1.0, s, b))


def white(v):
    return to_hex(v, v, v)


def luminance(hex_):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(c) for c in rgb(hex_))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def lab(hex_):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(c) for c in rgb(hex_))
    x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
    y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b

    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    fx, fy, fz = f(x / 0.95047), f(y), f(z / 1.08883)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def delta_e(a, b):
    return math.dist(lab(a), lab(b))


# A colour's wash over a utility card: `OLColorPair.wash` in OLShell.swift.
WASH_LIGHT, WASH_DARK = 0.4, 0.2


def mix(a, b, share):
    """`a` with `share` of `b` through it, channel by channel, rounded:
    `OLColorPair.mix`, whose rounding takes halves up."""
    return sum(math.floor(((a >> s) & 0xFF) * (1 - share) + ((b >> s) & 0xFF) * share + 0.5) << s
               for s in (16, 8, 0))


def walk(hex_, darker, ok):
    """Moves HSL lightness at the colour's hue and saturation until `ok`."""
    h, l, s = colorsys.rgb_to_hls(*rgb(hex_))
    current = hex_
    while not ok(current):
        l = l - STEP if darker else l + STEP
        if l <= 0 or l >= 1:
            return to_hex(*colorsys.hls_to_rgb(h, min(1, max(0, l)), s))
        current = to_hex(*colorsys.hls_to_rgb(h, l, s))
    return current


def readable(hex_, darker, backgrounds, ratio):
    return walk(hex_, darker, lambda c: all(contrast(c, bg) >= ratio for bg in backgrounds))


def under(fill, darker, words, ratio):
    """A fill that `words` read on at `ratio`."""
    return walk(fill, darker, lambda c: contrast(c, words) >= ratio)


def lift(hex_, step_de):
    """The next dark layer: brightness up at the same hue and saturation."""
    h, s, b = colorsys.rgb_to_hsv(*rgb(hex_))
    current = hex_
    while delta_e(current, hex_) < step_de:
        b += 0.005
        current = hsb(h, s, b)
    return current


def at_luminance_of(hex_, reference):
    """`hex_`'s hue and saturation at `reference`'s luminance: a tint the
    weight of a well, so words read on it as they do on the well."""
    h, _, s = colorsys.rgb_to_hls(*rgb(hex_))
    target, lo, hi = luminance(reference), 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if luminance(to_hex(*colorsys.hls_to_rgb(h, mid, s))) < target:
            lo = mid
        else:
            hi = mid
    return to_hex(*colorsys.hls_to_rgb(h, hi, s))


# MARK: the palette

def palette():
    out = generate_palette(SEED, "both", ITEMS, "Openlist")
    colours = {}
    for line in out.splitlines():
        m = re.search(r"static let (\w+)\s*= Color\(hue: ([\d.]+), saturation: ([\d.]+), brightness: ([\d.]+)\)", line)
        if m:
            colours[m.group(1)] = hsb(float(m.group(2)), float(m.group(3)), float(m.group(4)))
        m = re.search(r"static let (\w+) = Color\(white: ([\d.]+)\)", line)
        if m:
            colours[m.group(1)] = white(float(m.group(2)))
        m = re.search(r"static let (\w+) = Color\.white", line)
        if m:
            colours[m.group(1)] = 0xFFFFFF
    return out, colours


def derive():
    _, p = palette()
    tokens = {}   # name -> (light, dark, increasedLight, increasedDark, role, backgrounds-name)
    notes = {}

    def put(name, light, dark, ic_light=None, ic_dark=None, note=""):
        tokens[name] = (light, dark, ic_light if ic_light is not None else light,
                        ic_dark if ic_dark is not None else dark)
        notes[name] = note

    layer = delta_e(p["surface"], p["cardBackground"])

    # Surfaces
    put("ground", p["lightSurface"], p["surface"], note="Palette.lightSurface / Palette.surface: a dashboard's page")
    put("card", p["lightCardBackground"], p["cardBackground"],
        note="Palette.lightCardBackground / Palette.cardBackground: a dashboard's card")
    # One page in dark: a utility screen sits on the same near-black as a
    # dashboard, so moving between screens never changes the ground; the
    # modes differ in their cards. Light keeps the cream paper.
    put("canvas", p["lightCardBackground"], p["surface"],
        note="Palette.lightCardBackground / Palette.surface: a utility page (the dashboard's ground in dark)")
    utility_card = lift(p["cardBackground"], layer)
    put("surface", p["lightSurface"], utility_card,
        note="Palette.lightSurface / cardBackground one layer up: a utility card, row or sheet")
    dark_well = lift(utility_card, layer)
    put("sunken", p["lightSecondary"], dark_well,
        note="Palette.lightSecondary / one more layer up: wells, chips, tracks, bands")
    put("accentSoft", p["lightSecondary"], under(p["secondary"], True, p["textSecondary"], TEXT),
        note="Palette.lightSecondary / Palette.secondary darkened until textSecondary reads at 4.5:1")

    light_bgs = [tokens[n][0] for n in ("ground", "card", "canvas", "surface", "sunken", "accentSoft")]
    dark_bgs = [tokens[n][1] for n in ("ground", "card", "canvas", "surface", "sunken", "accentSoft")]

    def text(name, light_src, dark_src, extra_light=(), extra_dark=(), note=""):
        light = readable(light_src, True, light_bgs + list(extra_light), TEXT)
        dark = readable(dark_src, False, dark_bgs + list(extra_dark), TEXT)
        put(name, light, dark,
            readable(light, True, light_bgs + list(extra_light), TEXT_IC),
            readable(dark, False, dark_bgs + list(extra_dark), TEXT_IC), note)

    def graphic(name, light_src, dark_src, note=""):
        light = readable(light_src, True, light_bgs, GRAPHIC)
        dark = readable(dark_src, False, dark_bgs, GRAPHIC)
        put(name, light, dark, readable(light, True, light_bgs, GRAPHIC_IC),
            readable(dark, False, dark_bgs, GRAPHIC_IC), note)

    def fill(name, light_src, dark_src, words_light, words_dark, note="", dark_ratio=TEXT):
        """A fill its words read on: white on a dark fill, ink on a light one."""
        light_darker = luminance(words_light) > luminance(light_src)
        dark_darker = luminance(words_dark) > luminance(dark_src)
        light = under(light_src, light_darker, words_light, TEXT)
        dark = under(dark_src, dark_darker, words_dark, dark_ratio)
        put(name, light, dark, under(light, light_darker, words_light, TEXT_IC),
            under(dark, dark_darker, words_dark, TEXT_IC), note)

    # Hairlines
    hairline_dark = lift(dark_well, layer)
    put("line", p["lightSecondary"], hairline_dark,
        readable(p["lightSecondary"], True, [tokens["surface"][0]], HAIRLINE_IC),
        readable(hairline_dark, False, [tokens["surface"][1]], HAIRLINE_IC),
        "Palette.lightSecondary / one layer above a well; 3:1 on a card with Increase Contrast")
    graphic("lineStrong", p["lightSecondary"], p["secondary"],
            "Palette.lightSecondary / Palette.secondary at 3:1: an open checkbox's ring")

    # Words
    text("ink", p["lightTextPrimary"], p["textPrimary"], note="Palette.lightTextPrimary / Palette.textPrimary")
    text("muted", p["lightTextSecondary"], p["textSecondary"],
         note="Palette.lightTextSecondary / Palette.textSecondary at 4.5:1")

    # The picked part of a control on a well (a segment, a pill's off part):
    # it must stand out of the well, so in dark it is lighter than the well,
    # two layers up, then no lighter than ink still reads on at 4.5:1 (7:1,
    # where an outline takes over the separation).
    raised_dark = under(lift(lift(dark_well, layer), layer), True, tokens["ink"][1], TEXT)
    put("raised", p["lightSurface"], raised_dark, p["lightSurface"],
        under(raised_dark, True, tokens["ink"][3], TEXT_IC),
        "Palette.lightSurface / two layers above a well, ink at 4.5:1 (7:1): the picked part on a well")

    # The brand: Palette.primary
    # On a near-black page a mid-tone gold reads lighter than it measures, and
    # white on it at a bare 4.5:1 looks faint; in dark the fill walks on to
    # Increase Contrast's 7:1 in both contrasts: a bronze.
    fill("accent", p["lightPrimary"], p["primary"], p["textPrimary"], p["textPrimary"],
         "Palette.lightPrimary / Palette.primary under white words (7:1 in dark): filled buttons, the +, on-states",
         dark_ratio=TEXT_IC)
    put("onAccent", p["textPrimary"], p["textPrimary"], note="Palette.textPrimary: words on the accent")
    text("accentText", p["lightPrimary"], p["primary"],
         note="Palette.lightPrimary / Palette.primary at 4.5:1: links, the tab on show, brand figures")
    tokens["controlTint"] = tokens["accent"]
    notes["controlTint"] = "The accent: a native switch's or slider's on-state"
    graphic("star", p["lightPrimary"], p["primary"], "Palette.lightPrimary / Palette.primary at 3:1: the star")
    tokens["starText"] = tokens["accentText"]
    notes["starText"] = "The accent text: Starred"

    # The split complement: Palette.accent
    fill("highlight", p["lightAccent"], p["accent"], p["textPrimary"], p["textPrimary"],
         "Palette.lightAccent / Palette.accent under white words: badges, highlights")
    put("onHighlight", p["textPrimary"], p["textPrimary"], note="Palette.textPrimary: words on the highlight")
    text("info", p["lightAccent"], p["accent"],
         note="Palette.lightAccent / Palette.accent at 4.5:1: low priority, highlighted words")

    # Status: the palette's semantic colours
    danger_soft = (at_luminance_of(p["error"], tokens["sunken"][0]), at_luminance_of(p["error"], tokens["sunken"][1]))
    success_soft = (at_luminance_of(p["success"], tokens["sunken"][0]),
                    at_luminance_of(p["success"], tokens["sunken"][1]))
    text("danger", p["error"], p["error"], [danger_soft[0]], [danger_soft[1]],
         "Palette.error at 4.5:1, on its soft chip too")
    put("dangerSoft", *danger_soft, note="Palette.error at a well's lightness")
    danger = tokens["danger"]
    on_danger_dark = readable(danger[1], True, [danger[1]], TEXT)
    put("onDanger", 0xFFFFFF, on_danger_dark, 0xFFFFFF, readable(on_danger_dark, True, [danger[3]], TEXT_IC),
        "White in light mode; Palette.error darkened under the light danger in dark")
    graphic("success", p["success"], p["success"], "Palette.success at 3:1: a done tick")
    success = tokens["success"]
    put("onSuccess", 0xFFFFFF, readable(success[1], True, [success[1]], TEXT), 0xFFFFFF,
        readable(success[1], True, [success[3]], TEXT_IC),
        "White in light mode; Palette.success darkened on the light success in dark: Done's tick")
    text("successText", p["success"], p["success"], [success_soft[0]], [success_soft[1]],
         "Palette.success at 4.5:1, on its soft chip too")
    put("successSoft", *success_soft, note="Palette.success at a well's lightness")
    graphic("amber", p["warning"], p["warning"], "Palette.warning at 3:1: medium priority")

    # The tray and bulk bar: a dark slab in both appearances, white words on it.
    put("tray", p["surface"], dark_well, note="Palette.surface / a dark well: the tray and the bulk bar")
    put("onTray", p["textPrimary"], p["textPrimary"], note="Palette.textPrimary: words on the tray")
    # The floating bars over a page: a warm dark, never the page's near-black.
    put("floatingBar", utility_card, dark_well, p["cardBackground"], lift(dark_well, layer),
        "The dark mode's utility card in light, a warm dark a layer off the near-black page, and its well in "
        "dark; with Increase Contrast a layer further from the page (Palette.cardBackground, a layer above the "
        "well): the floating bars, the tray and Select's actions. White reads on it at 7:1 in each")

    # A ring's gradient: the brand between its two collection neighbours, as rings.
    below, above = (ITEMS - 1) // 2, ITEMS // 2
    graphic("ringStart", p[f"lightItem{below}"], p[f"item{below}"],
            f"Palette.lightItem{below} / Palette.item{below} at 3:1: a ring's start")
    graphic("ringEnd", p[f"lightItem{above}"], p[f"item{above}"],
            f"Palette.lightItem{above} / Palette.item{above} at 3:1: a ring's end")

    # The shadow light mode casts: the palette's near-black.
    put("warmShadow", p["surface"], p["surface"], note="Palette.surface: the light mode's shadows")

    # Heatmap's empty day with Increase Contrast: a layer darker (light) or lighter (dark).
    def darken_layer(hex_, step_de):
        h, s, b = colorsys.rgb_to_hsv(*rgb(hex_))
        current = hex_
        while delta_e(current, hex_) < step_de:
            b -= 0.005
            current = hsb(h, s, b)
        return current
    put("heatEmpty", tokens["sunken"][0], hairline_dark, darken_layer(tokens["sunken"][0], layer),
        lift(hairline_dark, layer), "A heatmap's empty day: a well, a layer apart with Increase Contrast")

    # The analogous collection: app-defined sets.
    for i in range(ITEMS):
        fill(f"item{i}", p[f"lightItem{i}"], p[f"item{i}"], tokens["ink"][0], tokens["ink"][1],
             f"Palette.lightItem{i} / Palette.item{i} under ink: card and poster fills")
        text(f"item{i}Text", p[f"lightItem{i}"], p[f"item{i}"],
             note=f"Palette.lightItem{i} / Palette.item{i} at 4.5:1: the set's glyphs, words and rings")

    # The shell's one selection (the dock's tab, the iPad sidebar's place on
    # show): the app's own wash (`OLColorPair.wash`, a utility card with 40% of
    # a fill through it in light, 20% in dark) of the collection's gold, the
    # brand's neighbour at a ring's end. Every place's words, the accent's
    # words and muted read on it at 4.5:1 (7:1 with Increase Contrast).
    gold = tokens[f"item{ITEMS // 2}"]
    surface = tokens["surface"]
    put("selection", mix(surface[0], gold[0], WASH_LIGHT), mix(surface[1], gold[1], WASH_DARK),
        mix(surface[2], gold[2], WASH_LIGHT), mix(surface[3], gold[3], WASH_DARK),
        f"Palette.item{ITEMS // 2}'s wash (40% light, 20% dark, through a utility card): the place on show's "
        "selection, under every place's words at 4.5:1 (7:1)")

    return p, tokens, notes, light_bgs, dark_bgs


def swift(tokens, notes):
    lines = []
    for name, (light, dark, il, id_) in tokens.items():
        lines.append(f"        /// {notes[name]}")
        if (il, id_) == (light, dark):
            lines.append(f"        static let {name} = OLColorPair(light: 0x{light:06X}, dark: 0x{dark:06X})")
        else:
            lines.append(f"        static let {name} = OLColorPair(light: 0x{light:06X}, dark: 0x{dark:06X}, "
                         f"increasedLight: 0x{il:06X}, increasedDark: 0x{id_:06X})")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", action="store_true")
    parser.add_argument("--palette", action="store_true", help="print the generator's enum Palette")
    parser.add_argument("--markdown", action="store_true", help="print the token table for IOS_TASTE.md")
    args = parser.parse_args()
    if args.palette:
        print(palette()[0])
        return
    p, tokens, notes, light_bgs, dark_bgs = derive()
    if args.markdown:
        print("| Token | Light | Dark | Increased light | Increased dark | From |")
        print("| --- | --- | --- | --- | --- | --- |")
        for name, (light, dark, il, id_) in tokens.items():
            print(f"| `{name}` | `{light:06X}` | `{dark:06X}` | `{il:06X}` | `{id_:06X}` | {notes[name]} |")
        return
    if not args.report:
        print(swift(tokens, notes))
        return
    for name, (light, dark, il, id_) in tokens.items():
        worst = lambda c, bgs: min(contrast(c, bg) for bg in bgs)  # noqa: E731
        print(f"{name:14} L {light:06X} {worst(light, light_bgs):5.2f}  D {dark:06X} {worst(dark, dark_bgs):5.2f}  "
              f"IL {il:06X} {worst(il, light_bgs):5.2f}  ID {id_:06X} {worst(id_, dark_bgs):5.2f}")


if __name__ == "__main__":
    main()
