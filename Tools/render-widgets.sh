#!/bin/bash
# Renders widget views to PNGs on the 2030 `Widgets` artboard's ground. Every
# case is drawn at the artboard's sizes (an iPhone Pro Max's),
#   build/widget-renders/<kind>-<size>[-<state>]-<mode>.png
# and at the smaller sizes macOS gives widgets (164, 344 x 164, 344 x 344,
# 704 x 344):
#   build/widget-renders/<kind>-<size>-real[-<state>]-<mode>.png
# Modes: light, dark, dimmed (the desktop in the background), tinted and
# clear (the iPhone's Home Screens). The views are the ones both the Mac and
# the iPhone widget extensions compile; "live" draws the iPhone's Live
# Activity, Dynamic Island and Lock Screen widgets.
#
#   ./Tools/render-widgets.sh                 every kind, both sizes
#   ./Tools/render-widgets.sh today upnext    just these
#   ./Tools/render-widgets.sh --real today    just the measured sizes (or --design)
#
#   OPENLIST_RENDER_SNAPSHOT=<widget-snapshot.json> [OPENLIST_RENDER_NOW=<ISO 8601|epoch>] \
#     ./Tools/render-widgets.sh --real upnext
#                                         also draws the snapshot a running app
#                                         wrote, at that moment: <kind>-<size>-app-<mode>.png
#
# Kinds: today upnext quickadd list agenda summary activity live.
# Only the requested widget files are compiled, so one kind renders even while
# another is broken. A development tool; not part of check.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

ALL=(today upnext quickadd list agenda summary activity live)
KINDS=()
# Empty for both sizes.
CANVAS=""
for arg in "$@"; do
    case "$arg" in
        --design) CANVAS=design ;;
        --real) CANVAS=real ;;
        *) KINDS+=("$arg") ;;
    esac
done
[ ${#KINDS[@]} -eq 0 ] && KINDS=("${ALL[@]}")

OUT_DIR=build/widget-renders
BIN=$(mktemp -d)
trap 'rm -rf "$BIN"' EXIT

FILES=()
FLAGS=()
for kind in "${KINDS[@]}"; do
    case "$kind" in
        today) type=Today ;;
        upnext) type=UpNext ;;
        quickadd|capture) type=QuickAdd; kind=quickadd ;;
        list) type=List ;;
        agenda) type=Agenda ;;
        summary) type=Summary ;;
        activity) type=Activity ;;
        live) type=Live ;;
        *) echo "Unknown kind: $kind (expected: ${ALL[*]})" >&2; exit 2 ;;
    esac
    if [ "$type" = Live ]; then
        FILES+=(OpenlistiOSWidget/FocusActivityViews.swift OpenlistiOSWidget/LockScreenWidgets.swift)
    else
        FILES+=("OpenlistWidget/Widgets/${type}Widget.swift")
    fi
    FLAGS+=("-DRENDER_$(echo "$type" | tr '[:lower:]' '[:upper:]')")
    mkdir -p "$OUT_DIR"
    # Only the sizes being redrawn, so the other set stays to compare with.
    case "$CANVAS" in
        design) find "$OUT_DIR" -name "$kind-*.png" ! -name "$kind-*-real*.png" -delete ;;
        real) rm -f "$OUT_DIR/$kind"-*-real*.png ;;
        *) rm -f "$OUT_DIR/$kind"-*.png ;;
    esac
done

xcrun swiftc -swift-version 6 -default-isolation MainActor \
  -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -enable-upcoming-feature MemberImportVisibility -target arm64-apple-macos27.0 \
  -DWIDGET_RENDER "${FLAGS[@]}" -o "$BIN/widget-render" \
  Shared/*.swift OpenlistWidget/Design/*.swift OpenlistWidget/Model/*.swift \
  OpenlistWidget/Timeline/*.swift OpenlistWidget/Intents/*.swift \
  "${FILES[@]}" Tools/WidgetRender/RenderCase.swift Tools/WidgetRender/main.swift

"$BIN/widget-render" "$OUT_DIR" $CANVAS
