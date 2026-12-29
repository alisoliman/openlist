#!/bin/bash
# Isolated interactive Mac demo. Uses the same workbench as handoff checks,
# with a memory-only library and no network, account or file grants.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${OPENLIST_PREVIEW_OUT:-$PWD/build/agents-preview}"
name="Openlist Agents Lab"
app="$out/$name.app"
id="solimanali.openlist.dev.AgentsLab"
mkdir -p "$out"
if [[ -e "$app" ]]; then
    [[ ! -L "$app" && $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" ]] ||
        { echo "Unexpected bundle at $app"; exit 1; }
    if ps -Ao comm= | grep -F "$app/Contents/MacOS/OpenlistAgentsLab" >/dev/null; then
        echo "Quit the offline preview before rebuilding it."
        exit 1
    fi
fi
temp=$(mktemp -d "$out/.build.XXXXXX")
trap 'rm -rf "$temp"' EXIT
next="$temp/$name.app"
mkdir -p "$next/Contents/MacOS" "$next/Contents/Resources"
python3 -B - "$next" "$name" "$id" <<'PY'
import plistlib, shutil, sys
from pathlib import Path
path, name, identifier = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
info = {
    'CFBundleIdentifier':identifier, 'CFBundleExecutable':'OpenlistAgentsLab',
    'CFBundleName':name, 'CFBundleDisplayName':name, 'LSMinimumSystemVersion':'27.0',
    'CFBundleVersion':'1', 'CFBundleShortVersionString':'1.0', 'NSHighResolutionCapable':True,
    'CFBundlePackageType':'APPL', 'LSMultipleInstancesProhibited':True
}
icon = Path('build/dev/DerivedData/Build/Products/Dev/Openlist Dev.app/Contents/Resources/OpenlistDev.icns')
if icon.is_file():
    shutil.copyfile(icon, path/'Contents/Resources'/icon.name)
    info['CFBundleIconFile'] = icon.name
(path/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
(path.parent/'preview.entitlements').write_bytes(plistlib.dumps({'com.apple.security.app-sandbox':True}))
PY
bash Tools/WidgetWorkbenchChecks/run.sh --compile-only "$next/Contents/MacOS/OpenlistAgentsLab" \
    agents-preview Tools/AgentsPreview openlist Shared
codesign --force --sign - --timestamp=none --options runtime --entitlements "$temp/preview.entitlements" "$next"
codesign --verify --strict --deep "$next"
if [[ -d "$app" ]]; then mv "$app" "$temp/old.app"; fi
if ! mv "$next" "$app"; then
    if [[ -d "$temp/old.app" ]]; then mv "$temp/old.app" "$app"; fi
    exit 1
fi
echo "Ready: $app"
