#!/bin/bash
# Renders every artboard to a PNG at its own size, to compare with the apps:
#
#   docs/design/render.sh [out-dir]   (default build/design)
#
# Needs Google Chrome, or CHROME set to another Chromium. SCALE=2 doubles the
# resolution.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=${1:-$ROOT/build/design}
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
mkdir -p "$OUT"
render() {
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor="${SCALE:-1}" \
        --user-data-dir="$WORK/$1" --window-size="$2,$3" --screenshot="$OUT/${1%.html}.png" \
        "file://$HERE/artboards/$1" > /dev/null 2>&1
}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export -f render
export HERE OUT CHROME WORK SCALE=${SCALE:-1}
python3 -I -c '
import json, sys
for board in json.load(open(sys.argv[1])):
    print(board["file"], board["width"], board["height"])
' "$HERE/artboards/index.json" | xargs -P 6 -L 1 bash -c 'render "$@"' _
echo "Rendered $(find "$OUT" -name '*.png' | wc -l | tr -d ' ') artboards to $OUT"
