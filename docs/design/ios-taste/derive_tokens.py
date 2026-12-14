#!/usr/bin/env python3
"""
Derives the iPhone's colour tokens (`OL.Pair` and `OL.Tint` in
SharediOS/OLTokens.swift, `enum Palette` in SharediOS/OLPalette.swift) from
the base below, so no token is picked by hand.

    python3 docs/design/ios-taste/derive_tokens.py --write    # rewrite both Swift files
    python3 docs/design/ios-taste/derive_tokens.py            # the OL.Pair literals
    python3 docs/design/ios-taste/derive_tokens.py --tints    # the OL.Tint literals
    python3 docs/design/ios-taste/derive_tokens.py --report   # each token's contrast
    python3 docs/design/ios-taste/derive_tokens.py --markdown # IOS_TASTE.md's table
    python3 docs/design/ios-taste/derive_tokens.py --palette  # OLPalette.swift's enum

The base is the Openlist 2030 canvas (docs/design/openlist-2030/PLAN.md,
"Tokens"): a warm grey ground under white cards, the ink as the only
accent, red for deadlines alone, and in dark a black ground with near-white
ink. The canvas draws wells, hairlines and glass as translucent ink or
white; those are `OL.Tint`s, which views draw as they are, and each has an
opaque `OL.Pair` too, composited over the ground, for widgets and the
contrast checks. Words and rings keep the canvas's own values where they
read; Increase Contrast walks them, at their own hue and saturation, until
they reach the stricter ratio.
"""

import argparse
import colorsys
import re
from pathlib import Path

TEXT, TEXT_IC = 4.5, 7.0
GRAPHIC, GRAPHIC_IC = 3.0, 4.5
HAIRLINE_IC = 3.0
STEP = 0.005
ROOT = Path(__file__).resolve().parents[3]


# MARK: colour maths

def to_hex(r, g, b):
    return (round(r * 255) << 16) | (round(g * 255) << 8) | round(b * 255)


def rgb(hex_):
    return ((hex_ >> 16) & 0xFF) / 255, ((hex_ >> 8) & 0xFF) / 255, (hex_ & 0xFF) / 255


def luminance(hex_):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(c) for c in rgb(hex_))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def over(top, alpha, below):
    """`top` at `alpha` composited over the opaque `below`, as the canvas's rgba()."""
    t, b = rgb(top), rgb(below)
    return to_hex(*(tc * alpha + bc * (1 - alpha) for tc, bc in zip(t, b)))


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

INK, WHITE, BLACK = 0x111214, 0xFFFFFF, 0x000000
DARK_INK = 0xF4F4F6

# Every seed, with where it comes from. Light first, then dark.
BASE = {
    "lightGround": (0xEEECE9, "The page: a warm grey (its faint white lights are drawn over it)"),
    "lightCard": (0xFFFFFF, "White: sheets, an open card, the picked segment"),
    "lightPanel": (over(WHITE, 0.55, 0xEEECE9), "A card on the ground: white at .55 over it"),
    "lightWell": (over(INK, 0.05, 0xEEECE9), "A well: the ink at .05 over the ground"),
    "lightHairline": (over(INK, 0.06, 0xEEECE9), "A hairline: the ink at .06 over the ground"),
    "lightRing": (0x9A9CA2, "Tertiary grey: the open checkbox's ring"),
    "lightIcon": (0x4A4C52, "Icons in bars"),
    "lightSecondaryStrong": (0x3A3C42, "Strong secondary text: a list's summary, a note"),
    "lightTextPrimary": (INK, "The ink: words, primary buttons, selected chips, ticks"),
    "lightTextSecondary": (0x63656B, "Secondary grey"),
    "lightDeadline": (0xC2362F, "Deadlines and destructive actions, the only red"),
    "lightSynced": (0x1F8F6A, "Synced"),
    "darkGround": (BLACK, "The dark page"),
    "darkPanel": (0x131416, "A card on the dark ground: white at about .07 over it"),
    "darkCard": (0x1C1D20, "Sheets and raised panels in dark"),
    "darkWell": (0x1A1B1E, "A dark well, a step above a card"),
    "darkHairline": (over(WHITE, 0.07, BLACK), "A dark hairline: white at .07 over the ground"),
    "darkRing": (0x6B6E76, "Dark tertiary grey: the open checkbox's ring"),
    "darkIcon": (0xC9CBD1, "Dark icons in bars"),
    "darkTextPrimary": (DARK_INK, "Dark ink"),
    "darkTextSecondary": (0xA1A3AA, "Dark secondary grey"),
    "darkDeadline": (0xFF8A80, "Dark deadline red"),
    "darkSynced": (0x3DBF94, "Dark synced green"),
    "darkDock": (0x1C1C1E, "The dark dock's glass"),
}

B = {name: value for name, (value, _) in BASE.items()}

COLLECTION_LIGHT = [0xF4F3F1, 0xF0EFEC, 0xECEAE7, 0xE8E6E3, 0xE4E2DF, 0xE0DEDB]
COLLECTION_DARK = [0x161719, 0x191A1C, 0x1C1D1F, 0x1F2022, 0x222325, 0x252629]


def derive():
    tokens = {}   # name -> (light, dark, increasedLight, increasedDark)
    notes = {}

    def put(name, light, dark, ic_light=None, ic_dark=None, note=""):
        tokens[name] = (light, dark, ic_light if ic_light is not None else light,
                        ic_dark if ic_dark is not None else dark)
        notes[name] = note

    put("ground", B["lightGround"], B["darkGround"], note="The page")
    put("card", B["lightCard"], B["darkCard"], note="Sheets and raised cards")
    put("canvas", B["lightGround"], B["darkGround"], note="The page (the ground)")
    put("surface", B["lightPanel"], B["darkPanel"], note="A card on the ground")
    put("sunken", B["lightWell"], B["darkWell"], note="A well: chips, fields, quiet buttons (opaque, over the ground)")
    put("accentSoft", B["lightWell"], B["darkWell"], note="A quiet button's well")

    # Where words sit: the page, cards and wells (chips, fields, quiet
    # buttons). The red sits on the page, cards and its own wash only
    # (`dangerSoft`), never on a neutral well.
    light_bgs = [tokens[n][0] for n in ("ground", "card", "surface")]
    dark_bgs = [tokens[n][1] for n in ("ground", "card", "surface")]
    light_wells = light_bgs + [tokens["sunken"][0]]
    dark_wells = dark_bgs + [tokens["sunken"][1]]

    def text(name, light, dark, on_wells=True, note=""):
        """The canvas's own value where it reads at 4.5:1, else walked to it."""
        lights, darks = (light_wells, dark_wells) if on_wells else (light_bgs, dark_bgs)
        light = readable(light, True, lights, TEXT)
        dark = readable(dark, False, darks, TEXT)
        put(name, light, dark, readable(light, True, lights, TEXT_IC),
            readable(dark, False, darks, TEXT_IC), note)

    def quiet(name, light, dark, note=""):
        """A graphic the canvas draws quieter than 3:1, as it has it; 4.5:1 with Increase Contrast."""
        put(name, light, dark, readable(light, True, light_wells, GRAPHIC_IC),
            readable(dark, False, dark_wells, GRAPHIC_IC), note)

    def fill(name, light_src, dark_src, words, ratio=TEXT, ratio_ic=TEXT_IC, note=""):
        """A fill its words read on: `words` is the words' four values (light,
        dark, and each with Increase Contrast), or one colour for all four.
        Increase Contrast measures the fill against the words' own Increase
        Contrast values, which have already moved away from it."""
        wl, wd, wil, wid = words if isinstance(words, tuple) else (words,) * 4
        light_darker = luminance(wl) > luminance(light_src)
        dark_darker = luminance(wd) > luminance(dark_src)
        light = under(light_src, light_darker, wl, ratio)
        dark = under(dark_src, dark_darker, wd, ratio)
        put(name, light, dark, under(light, light_darker, wil, ratio_ic),
            under(dark, dark_darker, wid, ratio_ic), note)

    # Opaque, for what can't draw the translucent one (widgets): in light
    # over the ground, which leaves it darker than every card; in dark over
    # the raised card, so it's lighter than every dark card and the ground,
    # rather than a groove darker than the cards it divides.
    dark_line = over(WHITE, 0.07, B["darkCard"])
    put("line", B["lightHairline"], dark_line,
        # Increase Contrast walks a neutral grey of the same lightness, so
        # the darker line doesn't turn the ground's warmth into a brown.
        readable(0xE0E0E0, True, [B["lightPanel"], B["lightCard"]], HAIRLINE_IC),
        readable(dark_line, False, [B["darkPanel"], B["darkCard"]], HAIRLINE_IC),
        "A hairline (opaque: over the ground in light, the card in dark)")
    quiet("lineStrong", B["lightRing"], B["darkRing"], "The open checkbox's ring, tertiary grey")
    put("ink", B["lightTextPrimary"], B["darkTextPrimary"], BLACK, WHITE, "Primary text")
    ink = tokens["ink"]
    text("muted", B["lightTextSecondary"], B["darkTextSecondary"], note="Secondary text")
    text("mutedStrong", B["lightSecondaryStrong"], B["darkIcon"], note="Strong secondary text: a list's summary, a note")
    text("icon", B["lightIcon"], B["darkIcon"], note="Icons in bars and on quiet buttons")
    put("raised", B["lightCard"], 0x3A3B3F, note="The picked segment on a well")
    put("accent", *ink, note="The ink as a fill: primary buttons, the +, selected chips")
    put("onAccent", WHITE, INK, note="On the ink's fill")
    put("accentText", *ink, note="The ink: links and the tab on show")
    put("star", *ink, note="The ink: selected symbols and progress")
    # A native switch's white knob on the ink's track: the ink in light;
    # in dark the near-white ink walked down until the knob reads at 3:1.
    # (from a neutral near-white, as walking the ink's faint blue would make it lilac).
    # Increased contrast raises the system off track to #8F8F94. Keep
    # the on track distinct from it as well as from the white knob.
    put("controlTint", INK, readable(0xF4F4F4, True, [WHITE], GRAPHIC), INK, 0x38383C,
        note="A switch's track under its white knob")
    put("starText", *ink, note="The ink: the flag's words")
    put("highlight", *ink, note="A badge: the ink")
    put("onHighlight", WHITE, INK, note="On a badge")
    put("info", *tokens["muted"], note="Informational text: the secondary grey")
    text("danger", B["lightDeadline"], B["darkDeadline"], on_wells=False, note="Deadlines and destructive actions")
    # The red's wash over the ground, lightened until the red's words read
    # on it at 4.5:1 (7:1).
    fill("dangerSoft", over(B["lightDeadline"], 0.08, B["lightGround"]), over(B["darkDeadline"], 0.14, B["darkGround"]),
         tokens["danger"], note="The red's wash, its words on it")
    fill("onDanger", WHITE, BLACK, tokens["danger"], note="On the red's fill")
    put("success", *ink, note="A done checkbox: the ink's fill")
    put("onSuccess", WHITE, INK, note="The tick on a done checkbox")
    put("successText", *tokens["muted"], note="When a task was done")
    fill("successSoft", B["lightWell"], B["darkWell"], tokens["successText"], note="A done label's well")
    text("synced", B["lightSynced"], B["darkSynced"], on_wells=False, note="Synced")
    put("amber", *tokens["muted"], note="Retired: the secondary grey")
    fill("tray", INK, 0x2A2B2F, WHITE, note="The toast: the ink's pill in light, a raised grey in dark")
    put("onTray", WHITE, WHITE, note="Words on the toast")
    put("floatingBar", *tokens["tray"], note="Select's bar, as the toast")
    put("dock", over(WHITE, 0.72, B["lightGround"]), over(B["darkDock"], 0.92, B["darkGround"]),
        note="The dock's glass (opaque, over the ground)")
    put("warmShadow", 0x1E1E3C, BLACK, note="Shadows: rgb(30,30,60) in light, as the canvas casts them")
    put("heatEmpty", *tokens["sunken"], note="An empty activity square")
    for i, (light, dark) in enumerate(zip(COLLECTION_LIGHT, COLLECTION_DARK)):
        fill(f"item{i}", light, dark, ink, note=f"Neutral collection swatch {i}")
        put(f"item{i}Text", *ink, note="Collection label")
    put("selection", over(INK, 0.13, tokens["dock"][0]), over(WHITE, 0.18, tokens["dock"][1]),
        note="The tab on show, a selected row (opaque, over the dock)")

    return tokens, notes, light_bgs, dark_bgs


# Translucent roles, drawn as they are: (colour, alpha) light, dark, and the
# alphas Increase Contrast raises them to.
TINTS = {
    "well": ((INK, 0.05), (WHITE, 0.07), (0.10, 0.14), "A well: chips, fields, quiet buttons"),
    "wellStrong": ((INK, 0.10), (WHITE, 0.18), (0.16, 0.26), "A pressed or picked well: Up next's play"),
    "tabSelected": ((INK, 0.13), (WHITE, 0.18), (0.20, 0.26), "The dock's tab on show"),
    "hairline": ((INK, 0.06), (WHITE, 0.07), (0.30, 0.32), "A hairline"),
    "rowLine": ((INK, 0.07), (WHITE, 0.07), (0.30, 0.32), "The line between task rows"),
    "panel": ((WHITE, 0.55), (WHITE, 0.07), (0.85, 0.12), "A card on the ground"),
    "pill": ((WHITE, 0.60), (WHITE, 0.07), (0.85, 0.12), "Today's \"3 to file\" pill"),
    "glass": ((WHITE, 0.70), (WHITE, 0.07), (0.92, 0.14), "A floating round button"),
    "glassRim": ((WHITE, 0.85), (WHITE, 0.08), (1.0, 0.24), "A floating button's rim"),
    "dock": ((WHITE, 0.72), (0x1C1C1E, 0.92), (0.94, 1.0), "The dock's glass"),
    "dockRim": ((WHITE, 0.85), (WHITE, 0.06), (1.0, 0.24), "The dock's rim"),
    "dangerWash": ((0xC2362F, 0.08), (0xFF8A80, 0.14), (0.12, 0.2), "The red's wash"),
    "scrim": ((INK, 0.22), (BLACK, 0.5), (0.3, 0.6), "Behind a sheet"),
}


def palette_swift():
    lines = ["// Base colors generated by docs/design/ios-taste/derive_tokens.py --palette.", "",
             "import SwiftUI", "", "enum Palette {", ""]
    for name, (value, note) in BASE.items():
        r, g, b = rgb(value)
        lines.append(f"    /// {note}")
        lines.append(f"    static let {name} = Color(.sRGB, red: {r:.4f}, green: {g:.4f}, blue: {b:.4f})  // #{value:06x}")
    lines.append("}")
    return "\n".join(lines) + "\n"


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


def tints_swift():
    lines = []
    for name, ((lc, la), (dc, da), (ila, ida), note) in TINTS.items():
        lines.append(f"        /// {note}")
        lines.append(f"        static let {name} = OLTint(light: 0x{lc:06X}, {la}, dark: 0x{dc:06X}, {da}, "
                     f"increased: {ila}, {ida})")
    return "\n".join(lines)


def splice(text, marker, body):
    pattern = re.compile(rf"(// BEGIN GENERATED {marker}[^\n]*\n).*?([ \t]*// END GENERATED {marker})", re.S)
    if not pattern.search(text):
        raise SystemExit(f"OLTokens.swift has no GENERATED {marker} markers")
    return pattern.sub(lambda m: m.group(1) + body + "\n" + m.group(2), text)


def write(tokens, notes):
    (ROOT / "SharediOS/OLPalette.swift").write_text(palette_swift())
    path = ROOT / "SharediOS/OLTokens.swift"
    text = splice(path.read_text(), "PAIRS", swift(tokens, notes))
    path.write_text(splice(text, "TINTS", tints_swift()))
    print("Wrote SharediOS/OLPalette.swift and SharediOS/OLTokens.swift")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", action="store_true")
    parser.add_argument("--palette", action="store_true", help="print the base as OLPalette.swift")
    parser.add_argument("--tints", action="store_true", help="print the OL.Tint literals")
    parser.add_argument("--markdown", action="store_true", help="print the token table for IOS_TASTE.md")
    parser.add_argument("--write", action="store_true", help="rewrite OLPalette.swift and OLTokens.swift's literals")
    args = parser.parse_args()
    if args.palette:
        print(palette_swift(), end="")
        return
    if args.tints:
        print(tints_swift())
        return
    tokens, notes, light_bgs, dark_bgs = derive()
    if args.write:
        write(tokens, notes)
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
