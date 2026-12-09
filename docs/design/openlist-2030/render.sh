#!/bin/bash
# Renders every Openlist 2030 artboard to a PNG at its canvas size, so the
# design can be compared with the apps without the Claude Design canvas:
#
#   docs/design/openlist-2030/render.sh [out-dir]   (default build/design-2030)
#
# The artboards are static HTML with inline styles. The two prototypes
# (OneClickDate, MacInbox) are templates driven by their <script>; the
# renders show their template, so read their logic for the behaviour.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
OUT=${1:-$ROOT/build/design-2030}
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
cp "$HERE"/source/*.dc.html "$WORK"/
cat > "$WORK/support.js" <<'JS'
window.DCLogic = class {};
document.addEventListener('DOMContentLoaded', () => {
  document.querySelectorAll('helmet').forEach(h => h.style.display = 'none');
  document.querySelectorAll('x-dc').forEach(x => x.style.display = 'block');
});
JS
python3 -I - "$HERE/source/canvas.json" <<'PY' > "$WORK/boards.txt"
import json, sys
d = json.load(open(sys.argv[1]))
for k in d['order']:
    b = d['boards'][k]
    print(k, b['w'], b['h'])
PY
while read -r file w h; do
    name=${file%.dc.html}
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor="${SCALE:-1}" \
        --window-size="$w,$h" --screenshot="$OUT/$name.png" "file://$WORK/$file" >/dev/null 2>&1
done < "$WORK/boards.txt"
echo "Rendered $(wc -l < "$WORK/boards.txt" | tr -d ' ') artboards to $OUT"
