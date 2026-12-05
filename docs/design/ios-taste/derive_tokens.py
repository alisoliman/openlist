#!/usr/bin/env python3
"""
Derives the iPhone's colour tokens (`OL.Pair` in SharediOS/OLTokens.swift)
from the base palette below, so no token is picked by hand.

    python3 docs/design/ios-taste/derive_tokens.py            # the Swift literals
    python3 docs/design/ios-taste/derive_tokens.py --report   # each token's contrast
    python3 docs/design/ios-taste/derive_tokens.py --markdown # IOS_TASTE.md's table
    python3 docs/design/ios-taste/derive_tokens.py --palette  # SharediOS/OLPalette.swift's enum
    python3 docs/design/ios-taste/derive_tokens.py --washes   # each list colour's wash, as OLListTint derives it

From round 4 the palette is ink on neutral grounds (the owner's call, December
2026): the accent is the ink itself, near-black in light mode and near-white
in dark, on Apple's own system greys. Colour is left to what means something:
a list's own colour (`ListAccent`, never derived here), red for late and the
done tick's green. `BASE` holds the seeds, the same values SharediOS/OLPalette.swift
spells out as `enum Palette`:

- Surfaces are Apple's system backgrounds and greys: every page on the
  grouped grey (#F2F2F7) under white cards in light (round 5, the owner's
  call: Today and Work too, as Settings), a neutral near-black under
  #1C1C1E, #2C2C2E and #3A3A3C in dark, each layer at least ΔE 4.5 from the
  one beneath.
- Words are apple.com's near-black (#1D1D1F) and near-white (#F5F5F7), and its
  secondary grey (#6E6E73, #A1A1A6), walked to their ratio.
- A colour that words, rings or a fill's words must read against moves its
  HSL lightness, at its own hue and saturation, in 0.5% steps until the ratio
  is met against every background it can sit on: darker in light mode,
  lighter in dark. A colour that already meets it stays as the base has it.
- Increase Contrast continues the same walk from the standard value to the
  stricter ratio: 7:1 for words, 4.5:1 for rings and symbols, 3:1 for
  hairlines. The ink goes to pure black and white.
"""

import argparse
import colorsys
import math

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


# MARK: the base

# Every seed, with where it comes from. Light first, then dark.
BASE = {
    # Light mode
    "lightSurface": (0xFFFFFF, "secondarySystemGroupedBackground: every card, row and sheet"),
    "lightGrouped": (0xF2F2F7, "systemGroupedBackground: every page"),
    "lightSecondary": (0xE5E5EA, "systemGray5: wells, chips, tracks, the selection"),
    "lightRule": (0xE5E5EA, "systemGray5: a hairline"),
    "lightBorder": (0x8E8E93, "systemGray: an open checkbox's ring"),
    "lightTextPrimary": (0x1D1D1F, "apple.com's near-black: the ink"),
    "lightTextSecondary": (0x6E6E73, "apple.com's secondary grey"),
    "lightPrimary": (0x1D1D1F, "the ink: the accent is the ink"),
    # Dark mode
    "surface": (0x0E0E10, "a neutral near-black: every page"),
    "cardBackground": (0x1C1C1E, "secondarySystemBackground: a dashboard's card"),
    "elevated": (0x2C2C2E, "tertiarySystemBackground: a utility card, row or sheet"),
    "secondary": (0x3A3A3C, "systemGray4: wells, chips, tracks, the selection"),
    "rule": (0x48484A, "systemGray3: a hairline"),
    "border": (0x8E8E93, "systemGray: an open checkbox's ring"),
    "raised": (0x636366, "systemGray2: a picked segment, as UISegmentedControl's"),
    "textPrimary": (0xF5F5F7, "apple.com's near-white: the ink"),
    "textSecondary": (0xA1A1A6, "apple.com's secondary grey"),
    "primary": (0xF5F5F7, "the ink: the accent is the ink"),
    # Colour that means something
    "success": (0x3FB362, "the honey palette's green, kept: done"),
    "error": (0xD94141, "the honey palette's red, kept: late, destructive"),
}

B = {name: value for name, (value, _) in BASE.items()}

# The analogous collection the honey palette had, kept as six steps of one
# neutral, palest first: what a dashboard card's mesh blends, and the app's
# own sets' fills. Their words are the ink.
COLLECTION_LIGHT = [0xF2F2F7, 0xEFEFF4, 0xECECF1, 0xE8E8ED, 0xE5E5EA, 0xE2E2E7]
COLLECTION_DARK = [0x2C2C2E, 0x303032, 0x343436, 0x38383A, 0x3C3C3E, 0x404042]


def derive():
    tokens = {}   # name -> (light, dark, increasedLight, increasedDark)
    notes = {}

    def put(name, light, dark, ic_light=None, ic_dark=None, note=""):
        tokens[name] = (light, dark, ic_light if ic_light is not None else light,
                        ic_dark if ic_dark is not None else dark)
        notes[name] = note

    # Surfaces. One page in both modes: every screen, dashboard or utility,
    # sits on the grouped grey under white cards in light (round 5: Today
    # and Work too, as Settings does), and on the same near-black in dark,
    # where the modes differ in their cards' layer.
    put("ground", B["lightGrouped"], B["surface"],
        note="systemGroupedBackground / a neutral near-black: a dashboard's page (the utility page's too)")
    put("card", B["lightSurface"], B["cardBackground"],
        note="White / secondarySystemBackground: a dashboard's card (white in light, as a utility card)")
    put("canvas", B["lightGrouped"], B["surface"],
        note="systemGroupedBackground / the near-black: a utility page (the dashboard's ground in both)")
    put("surface", B["lightSurface"], B["elevated"],
        note="White / tertiarySystemBackground: a utility card, row or sheet")
    put("sunken", B["lightSecondary"], B["secondary"],
        note="systemGray5 / systemGray4: wells, chips, tracks, bands")
    put("accentSoft", B["lightSecondary"], B["secondary"],
        note="The well: the ink's quiet buttons and soft fills (Fit, play), ink words on it")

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

    def fill(name, light_src, dark_src, words_light, words_dark, note=""):
        """A fill its words read on: white on a dark fill, ink on a light one."""
        light_darker = luminance(words_light) > luminance(light_src)
        dark_darker = luminance(words_dark) > luminance(dark_src)
        light = under(light_src, light_darker, words_light, TEXT)
        dark = under(dark_src, dark_darker, words_dark, TEXT)
        put(name, light, dark, under(light, light_darker, words_light, TEXT_IC),
            under(dark, dark_darker, words_dark, TEXT_IC), note)

    # Hairlines
    put("line", B["lightRule"], B["rule"],
        readable(B["lightBorder"], True, [tokens["surface"][0]], HAIRLINE_IC),
        readable(B["rule"], False, [tokens["surface"][1]], HAIRLINE_IC),
        "systemGray5 / systemGray3; 3:1 on a card with Increase Contrast (systemGray in light)")
    graphic("lineStrong", B["lightBorder"], B["border"], "systemGray at 3:1: an open checkbox's ring")

    # Words: the ink goes to pure black and white with Increase Contrast.
    ink_light = readable(B["lightTextPrimary"], True, light_bgs, TEXT)
    ink_dark = readable(B["textPrimary"], False, dark_bgs, TEXT)
    put("ink", ink_light, ink_dark, 0x000000, 0xFFFFFF,
        "apple.com's near-black / near-white; black and white with Increase Contrast")
    text("muted", B["lightTextSecondary"], B["textSecondary"],
         note="apple.com's secondary grey at 4.5:1")

    # The picked part of a control on a well (a segment, a pill's off part):
    # white in light; in dark systemGray2, as UISegmentedControl's, the ink
    # at 4.5:1 on it (7:1 with Increase Contrast, where it darkens a step and
    # an outline takes over the separation).
    raised_dark = under(B["raised"], True, tokens["ink"][1], TEXT)
    put("raised", B["lightSurface"], raised_dark, B["lightSurface"],
        under(raised_dark, True, tokens["ink"][3], TEXT_IC),
        "White / systemGray2, ink at 4.5:1 (7:1): the picked part on a well")

    # The accent is the ink: a near-black fill in light, a near-white one in
    # dark, the page's colour for its words.
    ink = tokens["ink"]
    put("accent", ink[0], ink[1], ink[2], ink[3],
        "The ink: filled buttons, the +, on-states, the selection's mark, the heatmap")
    put("onAccent", tokens["surface"][0], tokens["ground"][1], note="White / the page: words on the accent")
    put("accentText", *ink, note="The ink: links, the tab on show, hero figures")
    # A native switch's on-track: the ink in light; in dark a grey a white
    # knob shows on, as an ink track would hide it.
    put("controlTint", ink[0], 0x8E8E93, ink[2], 0x6C6C70,
        "The ink in light; systemGray in dark, under a native switch's white knob (3.3:1, 5:1 with Increase Contrast)")
    put("star", *ink, note="The ink: the star")
    put("starText", *ink, note="The ink: Starred")

    # The honey palette's split complement, retired: a neutral dark fill for
    # a badge, and the secondary grey for low priority and a calendar's events.
    put("highlight", 0x3A3A3C, 0x48484A, 0x2C2C2E, 0x3A3A3C,
        note="systemGray4's dark / systemGray3 under white words: badges (no colour of its own)")
    put("onHighlight", 0xFFFFFF, 0xFFFFFF, note="White: words on the highlight")
    tokens["info"] = tokens["muted"]
    notes["info"] = "The secondary grey: low priority, a calendar's events (no colour of its own)"

    # Status: red for late, green for done
    danger_soft = (at_luminance_of(B["error"], tokens["sunken"][0]), at_luminance_of(B["error"], tokens["sunken"][1]))
    success_soft = (at_luminance_of(B["success"], tokens["sunken"][0]),
                    at_luminance_of(B["success"], tokens["sunken"][1]))
    text("danger", B["error"], B["error"], [danger_soft[0]], [danger_soft[1]],
         "The red at 4.5:1, on its soft chip too")
    put("dangerSoft", *danger_soft, note="The red at a well's lightness")
    danger = tokens["danger"]
    on_danger_dark = readable(danger[1], True, [danger[1]], TEXT)
    put("onDanger", 0xFFFFFF, on_danger_dark, 0xFFFFFF, readable(on_danger_dark, True, [danger[3]], TEXT_IC),
        "White in light mode; The red darkened under the light danger in dark")
    graphic("success", B["success"], B["success"], "The green at 3:1: a done tick")
    success = tokens["success"]
    put("onSuccess", 0xFFFFFF, readable(success[1], True, [success[1]], TEXT), 0xFFFFFF,
        readable(success[1], True, [success[3]], TEXT_IC),
        "White in light mode; The green darkened on the light success in dark: Done's tick")
    text("successText", B["success"], B["success"], [success_soft[0]], [success_soft[1]],
         "The green at 4.5:1, on its soft chip too")
    put("successSoft", *success_soft, note="The green at a well's lightness")
    # Medium priority's amber, retired: priority is a flag in the ink, its
    # level in words. The name stays so no view breaks; its value is the
    # secondary grey.
    tokens["amber"] = tokens["muted"]
    notes["amber"] = "Retired (no amber): the secondary grey, for what drew medium priority"

    # The tray and bulk bar: a dark slab in both appearances, white words on it.
    put("tray", B["cardBackground"], B["secondary"], note="The dark card / its well: the tray and the bulk bar")
    put("onTray", 0xFFFFFF, 0xFFFFFF, note="White: words on the tray")
    # The floating bars over a page: a dark a layer off the near-black, never
    # the page itself.
    put("floatingBar", B["elevated"], B["secondary"], B["cardBackground"], B["rule"],
        "Dark mode's utility card in light, its well in dark; with Increase Contrast a layer further from the "
        "page: the floating bars, the tray and Select's actions. White reads on it at 7:1 in each")

    # A ring's gradient: the ink, from a step off it to the ink itself.
    put("ringStart", 0x3A3A3C, 0xD1D1D6, ink[2], ink[3],
        "systemGray4's dark / systemGray4's light, a step off the ink: a ring's start (the ink with Increase Contrast)")
    put("ringEnd", *ink, note="The ink: a ring's end")

    # The shadow light mode casts: black, at the opacity each elevation sets.
    put("warmShadow", 0x000000, 0x000000, note="Black: the light mode's shadows (no longer warm; the name stays)")

    # Heatmap's empty day: a quiet well under the ink's steps, a layer apart
    # with Increase Contrast.
    put("heatEmpty", 0xEBEBF0, B["elevated"], B["lightSecondary"], B["secondary"],
        "A heatmap's empty day: a quiet well, a layer stronger with Increase Contrast")

    # The app's own sets: six steps of one neutral, their words in the ink.
    for i in range(6):
        fill(f"item{i}", COLLECTION_LIGHT[i], COLLECTION_DARK[i], tokens["ink"][0], tokens["ink"][1],
             f"Neutral step {i}, ink on it: card meshes and the app's own chips")
        put(f"item{i}Text", *ink, note="The ink: a place's glyph and words")

    # The shell's one selection (the dock's tab, the iPad sidebar's place on
    # show, a row that's open): a well a step lighter than the chips' in
    # light, the well itself in dark. The ink and muted read on it at 4.5:1
    # (7:1 with Increase Contrast).
    put("selection", 0xE8E8ED, B["secondary"],
        note="A step lighter than the well (light) / the well (dark): the place on show's selection")

    return tokens, notes, light_bgs, dark_bgs


# MARK: a list's wash

# The list colours as Shared/ListAccent.swift stores them (the person's, never
# derived), and the Inbox's blue: only for the report; the app derives each
# wash at run time (`OLListTint`, SharediOS/OLColorMath.swift).
LIST_COLOURS = {
    "graphite": 0x6E6A73, "red": 0xD8434B, "orange": 0xE0861F, "amber": 0xE8A917, "green": 0x2F9E6E,
    "teal": 0x12807F, "blue": 0x2F6FE0, "indigo": 0x5B5BD6, "violet": 0x7C4DF0, "pink": 0xB8479A,
    "brown": 0xA0694B, "inbox": 0x3A7BD8,
}

# How far a list's wash sits from the card or page beneath it at its
# strongest, in CIE76 ΔE: a tint, about the step from the grouped grey to a
# white card, never a fill. The same for every colour, so amber is as faint
# as violet; a little less in dark, where a hue shows more.
WASH_DELTA_E = {"light": 6.0, "dark": 5.0}


def wash_top(hex_, base, dark, well):
    """A list's colour as a faint wash over `base`, at its strongest (the
    card's or page's top): `hex_` mixed into `base` until the mix is
    `WASH_DELTA_E` from it. In light it stops sooner if it would grow darker
    than a well (`well`, the sunken grey), so every word that reads on a well
    reads on it. In dark the mix is walked back down to the base's own
    lightness at its hue and saturation (the design's one move), so the wash
    adds the list's hue and never lifts the near-black into a grey haze: a
    warm colour mixed into a dark grey is what reads as mud. A grey list
    stays grey: one that never gets that far keeps the whole colour, walked
    down."""
    target = WASH_DELTA_E["dark" if dark else "light"]

    def at(share):
        mixed = mix(base, hex_, share)
        return walk(mixed, True, lambda c: luminance(c) <= luminance(base)) if dark else mixed

    def faint(colour):
        return delta_e(colour, base) <= target and (dark or luminance(colour) >= luminance(well))

    lo, hi = 0.0, 1.0
    if faint(at(hi)):
        return at(hi)
    for _ in range(24):
        mid = (lo + hi) / 2
        if faint(at(mid)):
            lo = mid
        else:
            hi = mid
    return at(lo)


def washes(tokens):
    ink, muted = tokens["ink"], tokens["muted"]
    for scheme, i, bases in (("light", 0, ("card", "canvas")), ("dark", 1, ("surface", "card", "ground"))):
        for base_name in bases:
            base = tokens[base_name][i]
            print(f"{scheme} over {base_name} ({base:06X})")
            for name, hex_ in LIST_COLOURS.items():
                top = wash_top(hex_, base, scheme == "dark", tokens["sunken"][i])
                print(f"  {name:9} {top:06X}  ΔE {delta_e(top, base):4.1f}  ink {contrast(ink[i], top):5.2f}  "
                      f"muted {contrast(muted[i], top):4.2f} ({contrast(muted[i + 2], top):4.2f} increased)  "
                      f"danger {contrast(tokens['danger'][i], top):4.2f}")


def palette_swift():
    lines = ["enum Palette {", ""]
    for name, (value, note) in BASE.items():
        r, g, b = rgb(value)
        lines.append(f"    /// {note}")
        lines.append(f"    static let {name} = Color(.sRGB, red: {r:.4f}, green: {g:.4f}, blue: {b:.4f})  // #{value:06x}")
    lines.append("}")
    return "\n".join(lines)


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
    parser.add_argument("--palette", action="store_true", help="print the base as OLPalette.swift's enum Palette")
    parser.add_argument("--markdown", action="store_true", help="print the token table for IOS_TASTE.md")
    parser.add_argument("--washes", action="store_true", help="print each list colour's wash and its words' contrast")
    args = parser.parse_args()
    if args.palette:
        print(palette_swift())
        return
    tokens, notes, light_bgs, dark_bgs = derive()
    if args.washes:
        washes(tokens)
        return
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
