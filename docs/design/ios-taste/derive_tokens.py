#!/usr/bin/env python3
"""
Derives the iPhone's colour tokens (`OL.Pair` in SharediOS/OLTokens.swift)
from the base palette below, so no token is picked by hand.

    python3 docs/design/ios-taste/derive_tokens.py            # the Swift literals
    python3 docs/design/ios-taste/derive_tokens.py --report   # each token's contrast
    python3 docs/design/ios-taste/derive_tokens.py --markdown # IOS_TASTE.md's table
    python3 docs/design/ios-taste/derive_tokens.py --palette  # SharediOS/OLPalette.swift's enum

Linear's dark canvas, charcoal surfaces, cool white ink and lavender primary
are the original swatches. The light appearance uses the same primary on a
light neutral canvas. Text and controls use lightness variants where an exact
swatch would fail contrast; Increase Contrast strengthens them further.
"""

import argparse
import colorsys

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



# MARK: the base

# Every seed, with where it comes from. Light first, then dark.
BASE = {
    "lightSurface": (0xFFFFFF, "Cards and sheets in light appearance"),
    "lightGrouped": (0xF2F2F5, "Light canvas"),
    "lightSecondary": (0xE4E5EA, "Light control well"),
    "lightRule": (0xD8D9DF, "Light hairline"),
    "lightBorder": (0x757880, "Light control outline"),
    "lightTextPrimary": (0x17181C, "Light primary text"),
    "lightTextSecondary": (0x62666D, "Muted grey"),
    "lightPrimary": (0x5E6AD2, "Lavender primary"),
    "surface": (0x08090A, "Near-black canvas"),
    "cardBackground": (0x0F1011, "Charcoal panel"),
    "elevated": (0x0F1011, "Charcoal card or sheet"),
    "secondary": (0x1B1C20, "Inset control well"),
    "rule": (0x23252A, "Charcoal hairline"),
    "border": (0x62666D, "Control outline"),
    "raised": (0x34363C, "Selected segment"),
    "textPrimary": (0xF7F8F8, "Primary text"),
    "textSecondary": (0x62666D, "Muted grey before text contrast adjustment"),
    "primary": (0x5E6AD2, "Lavender primary"),
}

B = {name: value for name, (value, _) in BASE.items()}

COLLECTION_LIGHT = [0xF2F2F5, 0xEFEFF3, 0xECECF0, 0xE9EAEE, 0xE6E7EB, 0xE3E4E8]
COLLECTION_DARK = [0x161719, 0x191A1C, 0x1C1D1F, 0x1F2022, 0x222325, 0x252629]


def derive():
    tokens = {}   # name -> (light, dark, increasedLight, increasedDark)
    notes = {}

    def put(name, light, dark, ic_light=None, ic_dark=None, note=""):
        tokens[name] = (light, dark, ic_light if ic_light is not None else light,
                        ic_dark if ic_dark is not None else dark)
        notes[name] = note

    put("ground", B["lightGrouped"], B["surface"], note="Page behind dashboard panels")
    put("card", B["lightSurface"], B["cardBackground"], note="Dashboard panel")
    put("canvas", B["lightGrouped"], B["surface"], note="Page behind lists and sheets")
    put("surface", B["lightSurface"], B["elevated"], note="Card, row or sheet")
    put("sunken", B["lightSecondary"], B["secondary"], note="Control well or track")
    put("accentSoft", 0xE5E7F7, 0x1A1D2D, note="Tint behind an active control")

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

    put("line", B["lightRule"], B["rule"],
        readable(B["lightRule"], True, [B["lightSurface"]], HAIRLINE_IC),
        readable(B["rule"], False, [B["elevated"]], HAIRLINE_IC), "Hairline between panels")
    graphic("lineStrong", B["lightBorder"], B["border"], "Outline of an unfilled control")
    put("ink", B["lightTextPrimary"], B["textPrimary"], 0x000000, 0xFFFFFF, "Primary text")
    ink = tokens["ink"]
    text("muted", B["lightTextSecondary"], B["textSecondary"], note="Secondary text at reading contrast")
    put("raised", B["lightSurface"], B["raised"], note="Picked segment on a control well")
    fill("accent", B["lightPrimary"], B["primary"], 0xFFFFFF, 0xFFFFFF, "Filled primary action")
    put("onAccent", 0xFFFFFF, 0xFFFFFF, note="Label on a primary action")
    text("accentText", B["lightPrimary"], B["primary"], note="Lavender for links and selected labels")
    graphic("star", B["lightPrimary"], B["primary"], "Lavender for selected symbols and progress")
    put("controlTint", *tokens["accent"], note="Switch track under its white knob")
    put("starText", *tokens["accentText"], note="Selected label")

    fill("highlight", 0x35373C, 0x35373C, 0xFFFFFF, 0xFFFFFF, "Neutral badge")
    put("onHighlight", 0xFFFFFF, 0xFFFFFF, note="Badge label")
    put("info", *tokens["muted"], note="Informational text")
    # Status is encoded by a check, warning glyph or action label. The
    # completion mark uses the same lavender as other active selections.
    put("danger", *ink, note="Destructive action or overdue label")
    put("dangerSoft", *tokens["sunken"], note="Warning or destructive action background")
    put("onDanger", 0xFFFFFF, B["surface"], note="Label on a destructive fill")
    put("success", *tokens["star"], note="Completed control")
    put("onSuccess", 0xFFFFFF, 0x08090A, note="Check on a completed control")
    put("successText", *tokens["accentText"], note="Completed label")
    put("successSoft", *tokens["accentSoft"], note="Completed label background")
    put("amber", *tokens["muted"], note="Secondary priority label")

    put("tray", B["cardBackground"], B["secondary"], note="Transient notice panel")
    put("onTray", 0xFFFFFF, 0xFFFFFF, note="Notice panel label")
    put("floatingBar", B["elevated"], B["secondary"], note="Floating action panel")
    put("warmShadow", 0x000000, 0x000000, note="Elevation shadow")
    put("heatEmpty", 0xEBEBF0, B["elevated"], B["lightSecondary"], B["secondary"], "Empty activity square")
    for i, (light, dark) in enumerate(zip(COLLECTION_LIGHT, COLLECTION_DARK)):
        fill(f"item{i}", light, dark, ink[0], ink[1], f"Neutral collection swatch {i}")
        put(f"item{i}Text", *ink, note="Collection label")
    put("selection", *tokens["accentSoft"], note="Selected tab or sidebar row")

    return tokens, notes, light_bgs, dark_bgs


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
    args = parser.parse_args()
    if args.palette:
        print(palette_swift())
        return
    tokens, notes, light_bgs, dark_bgs = derive()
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
