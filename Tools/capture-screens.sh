#!/bin/bash
# Screenshots of every screen of the iPhone, iPad and Mac apps, for design
# review, in one run that can be repeated after each round of fixes:
#
#   Tools/capture-screens.sh <out-dir> [all|ios|iphone|ipad|mac]   (default: all)
#
# Writes <out-dir>/<variant>/NN-screen.png for the variants iphone-light,
# iphone-dark, iphone-ax (AX3 text, accessibility-extra-large),
# iphone-contrast (dark with Increase Contrast), ipad-landscape (sidebar),
# ipad-portrait, mac-light and mac-dark, and <out-dir>/index.json: every
# file with its device, variant and screen, and every screen that couldn't
# be captured, with why (what it showed instead is in <out-dir>/_failures).
# A screen that can't be reached is recorded and the run goes on; the
# script fails only when it can't build or capture anything. If the disk
# nearly fills, the iOS run stops, keeping the screenshots it has taken.
#
# iOS: builds the app and UI tests unsigned, as run-ios-checks.sh does, and
# runs CaptureGalleryUITests on a throwaway iPhone simulator, then an iPad,
# deleting each afterwards. Every screen opens in a fresh review
# session on the fixture's library and clock (Wednesday 23 September 2026,
# 10:40; the status bar says so too), by launch route and accessibility
# identifier. Mac: builds Openlist Dev (build-dev.sh), copies it as a
# disposable review session with its own identity
# (solimanali.openlist.dev.capture: sample data, no iCloud, nothing shared
# with Openlist or Openlist Dev) and photographs each screen's window with
# screenshot.sh. Each screen is a launch (OpenlistOpenRoute), never a
# keystroke, so the Mac needs only Screen Recording, for the app running
# this script, and works with the screen locked. The Mac's sample data is
# dated from the moment of the run; its clock isn't pinned.
#
#   OPENLIST_CAPTURE_IPHONE      iPhone device type (default iPhone 18 Pro)
#   OPENLIST_CAPTURE_IPAD        iPad device type (default iPad Pro 11-inch (M5))
#   OPENLIST_CAPTURE_SKIP_BUILD  1 reuses the last builds
#   OPENLIST_CAPTURE_SCREENS     only these screens, by name or number
#                                ("settings trash 07"), updating the rest of
#                                an earlier run's output in place
#   OPENLIST_CAPTURE_PARALLEL    1 runs the iPhone and iPad side by side: faster
#                                on a quiet Mac with memory and disk to spare
#   OPENLIST_IOS_DERIVED_DATA    DerivedData directory (default build/ios/DerivedData)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
usage() { echo "Usage: Tools/capture-screens.sh <out-dir> [all|ios|iphone|ipad|mac]" >&2; exit 1; }
[[ $# -ge 1 && $# -le 2 ]] || usage
WHAT=${2:-all}
case "$WHAT" in all|ios|iphone|ipad|mac) ;; *) usage ;; esac
mkdir -p "$1"
OUT=$(cd "$1" && pwd)
[[ "$OUT" != "$ROOT" && "$OUT" != / ]] || { echo "Choose an output directory of its own" >&2; exit 1; }
WORK=$ROOT/build/capture
DERIVED=${OPENLIST_IOS_DERIVED_DATA:-$ROOT/build/ios/DerivedData}
IPHONE_TYPE=${OPENLIST_CAPTURE_IPHONE:-com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro}
IPAD_TYPE=${OPENLIST_CAPTURE_IPAD:-com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M5-12GB}
GALLERY=OpenlistiOSUITests/CaptureGalleryUITests
IPHONE_VARIANTS=(iphone-light iphone-dark iphone-ax iphone-contrast)
IPAD_VARIANTS=(ipad-landscape ipad-portrait)
MAC_VARIANTS=(mac-light mac-dark)
# The moment both apps' fixtures open on, Wednesday 23 September 2026, 10:40 in
# this Mac's time zone: the iPhone gallery's (OpenlistiOSUITests ReviewLaunch's
# mockupNow) and the Mac's OpenlistFixtureNow.
FIXTURE_NOW=2026-09-23T10:40:00
# NN-name|OpenlistOpenRoute|window (front: the frontmost, for Quick Add and Settings)
MAC_SHOTS=(
    "01-today|today|"
    "02-inbox|inbox|"
    "03-calendar|calendar|"
    "05-lists|lists|"
    "06-list-document|list:Weekend in Kyoto|"
    "07-task-details|task:Write interview feedback for Priya|"
    "08-activity|activity|"
    "09-search|search:plan|"
    "10-actions|actions|"
    "11-new-task|new-task:Buy yen for the trip fri 6pm ~15m #travel|"
    "12-quick-add|quick-add|front"
    "13-settings|settings|front"
    "14-trash|trash|"
    "15-review|agent-review|"
    "16-someday|someday|"
    "17-this-week|week|"
    "18-this-month|month|"
    "19-review-expanded|agent-review:expanded|"
)
RUNS_IPHONE=false RUNS_IPAD=false RUNS_MAC=false
case "$WHAT" in
    all) RUNS_IPHONE=true RUNS_IPAD=true RUNS_MAC=true ;;
    ios) RUNS_IPHONE=true RUNS_IPAD=true ;;
    iphone) RUNS_IPHONE=true ;;
    ipad) RUNS_IPAD=true ;;
    mac) RUNS_MAC=true ;;
esac
START=$(date +%s)
elapsed() { local s=$(( $(date +%s) - $1 )); echo "$((s / 60)) min $((s % 60)) s"; }

# Whether OPENLIST_CAPTURE_SCREENS takes NN-name: all do without it.
selected() {
    [[ -n "${OPENLIST_CAPTURE_SCREENS:-}" ]] || return 0
    local token
    for token in ${OPENLIST_CAPTURE_SCREENS//,/ }; do
        [[ $token == "$1" || $token == "${1%%-*}" || $token == "${1#*-}" ]] && return 0
    done
    return 1
}
# The gallery's tests (testNN_name, screenshot NN-name) this run takes.
ONLY_TESTING=()
while read -r test; do
    shot=${test#test}
    shot=${shot//_/-}
    if [[ -n "${OPENLIST_CAPTURE_SCREENS:-}" ]] && selected "$shot"; then ONLY_TESTING+=("-only-testing:$GALLERY/$test"); fi
done < <(grep -oE 'func test[0-9]{2}_[a-z0-9_]+\(\)' "$GALLERY.swift" | sed -E 's/func (test[^(]+)\(\)/\1/')
if [[ -z "${OPENLIST_CAPTURE_SCREENS:-}" ]]; then
    ONLY_TESTING=("-only-testing:$GALLERY")
elif [[ ${#ONLY_TESTING[@]} -eq 0 ]]; then
    RUNS_IPHONE=false RUNS_IPAD=false
fi
MAC_TAKES=false
for shot in "${MAC_SHOTS[@]}"; do if selected "${shot%%|*}"; then MAC_TAKES=true; fi; done
$MAC_TAKES || RUNS_MAC=false
RAN=()
if $RUNS_IPHONE; then RAN+=("${IPHONE_VARIANTS[@]}"); fi
if $RUNS_IPAD; then RAN+=("${IPAD_VARIANTS[@]}"); fi
if $RUNS_MAC; then RAN+=("${MAC_VARIANTS[@]}"); fi
[[ ${#RAN[@]} -gt 0 ]] || { echo "No screen matches OPENLIST_CAPTURE_SCREENS=$OPENLIST_CAPTURE_SCREENS" >&2; exit 1; }

# Only what this run replaces: a variant it doesn't take keeps its files,
# and so do the screens it doesn't take.
for variant in "${RAN[@]}"; do
    rm -rf "${WORK:?}/$variant"
    [[ -n "${OPENLIST_CAPTURE_SCREENS:-}" ]] || rm -rf "${OUT:?}/$variant" "$OUT/_failures/$variant"
done
mkdir -p "$WORK"
rm -f "$WORK/ios-failed"
: > "$WORK/simulators"

cleanup() {
    while read -r udid; do
        [[ -n "$udid" ]] || continue
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        xcrun simctl delete "$udid" >/dev/null 2>&1 || true
    done < "$WORK/simulators"
    if [[ -n "${MAC_COPY:-}" ]]; then pkill -f "$MAC_COPY/Contents/MacOS/" 2>/dev/null || true; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# MARK: iOS

# One variant on a booted simulator: its appearance, contrast and text size,
# then the gallery, into <variant>/run.xcresult.
ios_variant() {
    local udid=$1 variant=$2 appearance=$3 contrast=$4 size=$5 category=$6 orientation=$7
    local dir=$WORK/$variant started
    started=$(date +%s)
    mkdir -p "$dir"
    xcrun simctl ui "$udid" appearance "$appearance" || echo "$variant: couldn't set the $appearance appearance" >&2
    xcrun simctl ui "$udid" increase_contrast "$contrast" || echo "$variant: couldn't set Increase Contrast" >&2
    xcrun simctl ui "$udid" content_size "$size" || echo "$variant: couldn't set the $size text size" >&2
    printf '{"appearance": "%s", "increaseContrast": %s, "contentSize": "%s", "orientation": "%s"}\n' \
        "$appearance" "$([[ $contrast == enabled ]] && echo true || echo false)" "$size" "$orientation" > "$dir/settings.json"
    sleep 2
    # A test that fails is run once more, as a loaded simulator can time out.
    # Each screenshot is also saved to shots/ as it's taken.
    TEST_RUNNER_OPENLIST_CAPTURE=1 TEST_RUNNER_OPENLIST_CAPTURE_ORIENTATION=$orientation \
    TEST_RUNNER_OPENLIST_CAPTURE_CONTENT_SIZE=$category TEST_RUNNER_OPENLIST_CAPTURE_DIR=$dir/shots \
        xcodebuild -xctestrun "$XCTESTRUN" -destination "id=$udid" "${ONLY_TESTING[@]}" \
        -parallel-testing-enabled NO -retry-tests-on-failure -test-iterations 2 \
        -collect-test-diagnostics never -resultBundlePath "$dir/run.xcresult" \
        test-without-building > "$dir/test.log" 2>&1 &
    local run=$!
    # A full disk would fail more than this run: stop before it fills.
    while kill -0 "$run" 2> /dev/null; do
        if (( $(df -m "$WORK" | awk 'NR == 2 { print $4 }') < 700 )); then
            echo "Stopped when the disk had under 700 MB free" | tee "$dir/stopped" >&2
            kill "$run" 2> /dev/null || true
            pkill -f "xcodebuild -xctestrun .*-destination id=$udid" 2> /dev/null || true
        fi
        sleep 5
    done
    wait "$run" || true
    if [[ -d "$dir/run.xcresult" ]]; then
        xcrun xcresulttool export attachments --path "$dir/run.xcresult" --output-path "$dir/attachments" > /dev/null 2>&1 || true
        xcrun xcresulttool get test-results tests --path "$dir/run.xcresult" --compact > "$dir/tests.json" 2>/dev/null || true
    fi
    local passed failed
    passed=$(grep -cE "^Test Case .*CaptureGalleryUITests.* passed \(" "$dir/test.log" || true)
    failed=$(grep -cE "^Test Case .*CaptureGalleryUITests.* failed \(" "$dir/test.log" || true)
    echo "$variant: $passed passed, $failed failed runs in $(elapsed "$started")"
}

# A throwaway simulator of `type` for `variants`, deleted afterwards.
ios_device() {
    local label=$1 type=$2; shift 2
    local runtime udid
    runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
kind = sys.argv[1]
def version(r): return tuple(int(p) for p in r["version"].split("."))
found = [r for r in json.load(sys.stdin)["runtimes"]
         if r.get("platform") == "iOS" and r.get("isAvailable") and version(r) >= (27,)
         and any(t.get("identifier") == kind for t in r.get("supportedDeviceTypes", []))]
print(max(found, key=version)["identifier"] if found else "")' "$type")
    if [[ -z "$runtime" ]]; then
        echo "$label: no iOS 27 simulator runtime for $type. Install it with: xcodebuild -downloadPlatform iOS" >&2
        return 1
    fi
    udid=$(xcrun simctl create "Openlist Capture $label $$" "$type" "$runtime")
    echo "$udid" >> "$WORK/simulators"
    xcrun simctl bootstatus "$udid" -b > "$WORK/$label-boot.log" 2>&1 || { tail -20 "$WORK/$label-boot.log" >&2; return 1; }
    # The fixture's Wednesday 23 September 2026, 10:40 (an ISO time also sets
    # the iPad's date; simctl takes it only with milliseconds), and a full,
    # quiet status bar.
    local fixture_time
    fixture_time=$(python3 -c 'import datetime; print(datetime.datetime(2026, 9, 23, 10, 40).astimezone().isoformat(timespec="milliseconds"))')
    xcrun simctl status_bar "$udid" override --dataNetwork wifi --wifiMode active --wifiBars 3 \
        --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
    # Set the clock separately. With the other overrides in the same call,
    # iPadOS 27 can show Saturday even though the fixture is a Wednesday.
    xcrun simctl status_bar "$udid" override --time "$fixture_time" || true
    for spec in "$@"; do
        IFS='|' read -r variant appearance contrast size category orientation <<< "$spec"
        mkdir -p "$WORK/$variant"
        printf '{"device": "%s", "deviceType": "%s", "runtime": "%s"}\n' "$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
print(next(t["name"] for t in json.load(sys.stdin)["devicetypes"] if t["identifier"] == sys.argv[1]))' "$type")" \
            "$type" "$runtime" > "$WORK/$variant/device.json"
        ios_variant "$udid" "$variant" "$appearance" "$contrast" "$size" "$category" "$orientation"
    done
    xcrun simctl shutdown "$udid" > /dev/null 2>&1 || true
    xcrun simctl delete "$udid" > /dev/null 2>&1 || true
}

capture_ios() {
    local started free
    started=$(date +%s)
    # A simulator takes a few gigabytes; a full disk fails everything at once.
    free=$(df -g "$WORK" | awk 'NR == 2 { print $4 }')
    if (( free < 4 )); then
        echo "Only ${free} GB free on this disk; the iOS capture needs about 4. Free some space and run again." | tee "$WORK/ios-failed" >&2
        return 0
    fi
    if [[ "${OPENLIST_CAPTURE_SKIP_BUILD:-}" != 1 ]] || ! ls "$DERIVED"/Build/Products/*.xctestrun > /dev/null 2>&1; then
        echo "Building the iOS app and its UI tests"
        source Tools/local-build.sh
        xcodebuild -project openlist.xcodeproj -scheme OpenlistiOS -configuration Debug \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
            ${LOCAL_BUILD[@]+"${LOCAL_BUILD[@]}"} CODE_SIGNING_ALLOWED=NO ICLOUD_CONTAINER_ENVIRONMENT= build-for-testing > "$WORK/ios-build.log" 2>&1 || {
            tail -60 "$WORK/ios-build.log" >&2
            echo "The iOS build failed; see $WORK/ios-build.log" > "$WORK/ios-failed"
            return 0
        }
        echo "Built in $(elapsed "$started")"
    fi
    XCTESTRUN=$(ls -t "$DERIVED"/Build/Products/*.xctestrun | sed -n 1p)
    #       variant         appearance contrast  simctl size                category                                 orientation
    local iphone=("iphone-light|light|disabled|large||portrait"
                  "iphone-dark|dark|disabled|large||portrait"
                  "iphone-ax|light|disabled|accessibility-extra-large|UICTContentSizeCategoryAccessibilityXL|portrait"
                  "iphone-contrast|dark|enabled|large||portrait")
    local ipad=("ipad-landscape|light|disabled|large||landscape"
                "ipad-portrait|light|disabled|large||portrait")
    # One simulator at a time by default: two, each with gigabytes of memory
    # and disk, can starve a busy Mac until UI queries time out.
    if ! $RUNS_IPHONE; then
        ios_device ipad "$IPAD_TYPE" "${ipad[@]}" || true
    elif ! $RUNS_IPAD; then
        ios_device iphone "$IPHONE_TYPE" "${iphone[@]}" || true
    elif [[ "${OPENLIST_CAPTURE_PARALLEL:-}" == 1 ]]; then
        ios_device iphone "$IPHONE_TYPE" "${iphone[@]}" &
        local phone=$!
        ios_device ipad "$IPAD_TYPE" "${ipad[@]}" &
        local pad=$!
        wait "$phone" || true
        wait "$pad" || true
    else
        ios_device iphone "$IPHONE_TYPE" "${iphone[@]}" || true
        ios_device ipad "$IPAD_TYPE" "${ipad[@]}" || true
    fi
    echo "iOS captured in $(elapsed "$started")"
}

# MARK: Mac


mac_record() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> "$WORK/mac-results.tsv"; }

mac_quit() {
    pkill -f "$MAC_COPY/Contents/MacOS/" 2>/dev/null || return 0
    for _ in $(seq 1 30); do
        pgrep -f "$MAC_COPY/Contents/MacOS/" > /dev/null || return 0
        sleep 0.2
    done
    pkill -9 -f "$MAC_COPY/Contents/MacOS/" 2>/dev/null || true
}

capture_mac() {
    local started session app shot variant appearance
    started=$(date +%s)
    : > "$WORK/mac-results.tsv"
    fail_all() {
        for appearance in light dark; do
            for shot in "${MAC_SHOTS[@]}"; do
                if selected "${shot%%|*}"; then mac_record "mac-$appearance" "${shot%%|*}" failed "$1"; fi
            done
        done
        echo "Mac: $1" >&2
    }
    # Window capture without Screen Recording gives the desktop, not the app.
    local probe=$WORK/screen-recording-probe
    if [[ ! -x "$probe" ]]; then
        printf 'import CoreGraphics\nexit(CGPreflightScreenCaptureAccess() ? 0 : 1)\n' > "$probe.swift"
        xcrun swiftc -o "$probe" "$probe.swift" 2>/dev/null || true
    fi
    if [[ -x "$probe" ]] && ! "$probe"; then
        fail_all "Screen Recording is off for the app running this script (such as Terminal): turn it on in System Settings › Privacy & Security › Screen & System Audio Recording, then run again"
        return 0
    fi
    if [[ "${OPENLIST_CAPTURE_SKIP_BUILD:-}" != 1 ]] || [[ ! -d "build/dev/DerivedData/Build/Products/Dev/Openlist Dev.app" ]]; then
        echo "Building Openlist Dev"
        ./Tools/build-dev.sh > "$WORK/mac-build.log" 2>&1 || {
            tail -60 "$WORK/mac-build.log" >&2
            fail_all "The Openlist Dev build failed; see build/capture/mac-build.log"
            return 0
        }
    fi
    # A disposable review session: SampleData seeds it with the iPhone's
    # library, its clock is pinned to the iPhone gallery's moment
    # (OpenlistFixtureNow, at every launch), iCloud and the global shortcuts
    # stay off, and its own identity keeps its container apart.
    session=Capture-$(date +%Y%m%d%H%M%S)
    MAC_COPY="$WORK/mac/Openlist Dev Capture.app"
    rm -rf "$WORK/mac"
    mkdir -p "$WORK/mac"
    ditto "build/dev/DerivedData/Build/Products/Dev/Openlist Dev.app" "$MAC_COPY"
    # Its widget's identity would no longer be the app's.
    rm -rf "$MAC_COPY/Contents/PlugIns/OpenlistWidget.appex"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier solimanali.openlist.dev.capture" \
        -c "Add :OpenlistReviewSession string $session" "$MAC_COPY/Contents/Info.plist"
    codesign --force --sign - --timestamp=none --options runtime \
        --entitlements build/dev/app.entitlements "$MAC_COPY" > /dev/null 2>&1 || {
        fail_all "Couldn't sign the capture copy of Openlist Dev"
        return 0
    }
    mac_quit
    local first=1
    for appearance in light dark; do
        variant=mac-$appearance
        mkdir -p "$OUT/$variant"
        for shot in "${MAC_SHOTS[@]}"; do
            local name route window file captured=""
            IFS='|' read -r name route window <<< "$shot"
            selected "$name" || continue
            file=$OUT/$variant/$name.png
            open -n -F --env "OpenlistOpenRoute=$route" --env "OpenlistFixtureNow=$FIXTURE_NOW" "$MAC_COPY" --args -settings.appearance "$appearance" \
                -ApplePersistenceIgnoreState YES "-NSWindow Frame main" "120 120 1280 800 0 0 1920 1050"
            # ReviewScript starts typing at 1.8 s, then takes 80 ms per
            # character. Let the last token and its chip settle.
            if [[ "$route" == new-task:* ]]; then
                sleep 8
            else
                sleep $(( first ? 6 : 3 ))
            fi
            first=0
            for _ in 1 2 3; do
                if OPENLIST_APP="$MAC_COPY" OPENLIST_WINDOW="$window" ./Tools/screenshot.sh "$file" > "$WORK/mac-shot.log" 2>&1 \
                    && [[ -s "$file" ]]; then
                    captured=1
                    break
                fi
                sleep 2
            done
            if [[ -n "$captured" ]]; then
                mac_record "$variant" "$name" captured ""
            else
                mac_record "$variant" "$name" failed "No Openlist window to capture: $(tail -1 "$WORK/mac-shot.log")"
            fi
            mac_quit
        done
    done
    # The session's library and preferences, in the copy's own container.
    local container=$HOME/Library/Containers/solimanali.openlist.dev.capture/Data/Library
    rm -rf "$container/Application Support/Openlist-Review-$session"
    rm -f "$container/Preferences/solimanali.openlist.review.$session.plist"
    echo "Mac captured in $(elapsed "$started")"
}

# MARK: Run

if $RUNS_IPHONE || $RUNS_IPAD; then capture_ios; fi
if $RUNS_MAC; then capture_mac; fi

DURATION=$(( $(date +%s) - START ))
mac_names=()
for shot in "${MAC_SHOTS[@]}"; do mac_names+=("${shot%%|*}"); done
OPENLIST_CAPTURE_MAC="${mac_names[*]}" OPENLIST_CAPTURE_SCREENS="${OPENLIST_CAPTURE_SCREENS:-}" FIXTURE_NOW="$FIXTURE_NOW" \
python3 - "$OUT" "$WORK" "$GALLERY" "$DURATION" "$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- . 2>/dev/null || echo -dirty)" \
    "${RAN[@]}" <<'PY'
import datetime, json, os, re, shutil, struct, subprocess, sys
from pathlib import Path

out, work, gallery = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
duration, commit, ran = int(sys.argv[4]), sys.argv[5], sys.argv[6:]
tokens = os.environ.get('OPENLIST_CAPTURE_SCREENS', '').replace(',', ' ').split()

def selected(shot):
    return not tokens or any(t in (shot, shot[:2], shot[3:]) for t in tokens)

# Each platform's screens, in order: the gallery's from its test names.
source = (Path.cwd() / f'{gallery}.swift').read_text()
ios_screens = [s for s in (f'{n}-{m.replace("_", "-")}' for n, m in re.findall(r'func test(\d\d)_(\w+)\(\)', source))
               if selected(s)]
mac_screens = [s for s in os.environ.get('OPENLIST_CAPTURE_MAC', '').split() if selected(s)]

def size(png):
    data = png.read_bytes()[:24]
    return struct.unpack('>II', data[16:24]) if data[:8] == b'\x89PNG\r\n\x1a\n' else (None, None)

files, failures, variants, taken = [], [], {}, set()

def captured(variant, shot, path):
    width, height = size(path)
    taken.add((variant, shot[3:]))
    stale = out / '_failures' / variant / f'{shot}.png'
    if stale.is_file():
        stale.unlink()
    files.append({'path': str(path.relative_to(out)), 'variant': variant, 'device': variants[variant].get('device'),
                  'platform': 'mac' if variant.startswith('mac') else 'ios', 'order': int(shot[:2]),
                  'screen': shot[3:], 'width': width, 'height': height})

def failed(variant, shot, reason, debug=None):
    taken.add((variant, shot[3:]))
    failures.append({'variant': variant, 'order': int(shot[:2]), 'screen': shot[3:], 'reason': reason,
                     **({'debugScreenshot': str(debug.relative_to(out))} if debug else {})})

def messages(node):
    found = [node['name']] if node.get('nodeType') == 'Failure Message' else []
    return found + [m for child in node.get('children', []) for m in messages(child)]

def cases(node):
    if node.get('nodeType') == 'Test Case':
        return [node]
    return [case for child in node.get('children', []) for case in cases(child)]

for variant in [v for v in ran if not v.startswith('mac')]:
    folder = work / variant
    meta = {}
    for part in ('device.json', 'settings.json'):
        if (folder / part).is_file():
            meta.update(json.loads((folder / part).read_text()))
    variants[variant] = meta
    if (work / 'ios-failed').is_file():
        for shot in ios_screens:
            failed(variant, shot, (work / 'ios-failed').read_text().strip())
        continue
    # Screenshots from the result bundle, the latest of each name so a
    # retried test's passing run wins; else as the test saved them, which a
    # run cut short still has.
    found = {}
    manifest = folder / 'attachments' / 'manifest.json'
    if manifest.is_file():
        for test in json.loads(manifest.read_text()):
            for item in test.get('attachments', []):
                match = re.match(r'((?:failed-)?\d\d-[a-z0-9-]+?)(?:_\d+_[0-9A-Fa-f-]+)?\.png$', item['suggestedHumanReadableName'])
                if match:
                    latest = (item.get('repetitionNumber', 1), item.get('timestamp', 0), folder / 'attachments' / item['exportedFileName'])
                    found[match.group(1)] = max(found.get(match.group(1), latest), latest)[:3]
    for png in (folder / 'shots').glob('*.png') if (folder / 'shots').is_dir() else []:
        found.setdefault(png.stem, (0, 0, png))
    results = {}
    if (folder / 'tests.json').is_file():
        for case in cases(json.loads((folder / 'tests.json').read_text())):
            name = re.match(r'test(\d\d)_(\w+)\(', case['name'])
            if name:
                results[f'{name.group(1)}-{name.group(2).replace("_", "-")}'] = case
    stopped = (folder / 'stopped').read_text().strip() if (folder / 'stopped').is_file() else None
    (out / variant).mkdir(parents=True, exist_ok=True)
    for shot in ios_screens:
        # Its screenshot is the test's last step, so one taken is the screen reached.
        if shot in found:
            target = out / variant / f'{shot}.png'
            shutil.copyfile(found[shot][2], target)
            # The simulator saves landscape screens in the portrait frame,
            # turned a quarter clockwise: turn them back upright.
            if variant.endswith('landscape'):
                width, height = struct.unpack('>II', target.read_bytes()[16:24])
                if height > width:
                    subprocess.run(['sips', '-r', '270', str(target)], check=True, capture_output=True)
            captured(variant, shot, target)
            continue
        debug = None
        if f'failed-{shot}' in found:
            debug = out / '_failures' / variant / f'{shot}.png'
            debug.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(found[f'failed-{shot}'][2], debug)
        case = results.get(shot)
        if case is not None:
            reasons = list(dict.fromkeys(messages(case)))
            failed(variant, shot, reasons[-1] if reasons else f'{case.get("result", "No result")} without a screenshot', debug)
        else:
            failed(variant, shot, (stopped or 'The run stopped before this screen')
                   + f'; see build/capture/{variant}/test.log', debug)

mac_results = work / 'mac-results.tsv'
rows = [line.split('\t') for line in mac_results.read_text().splitlines()] if mac_results.is_file() else []
for variant in [v for v in ran if v.startswith('mac')]:
    variants[variant] = {'device': 'Mac', 'appearance': variant.split('-')[1], 'window': '1280×800 points'}
    recorded = {shot: (status, reason) for row_variant, shot, status, reason in rows if row_variant == variant}
    for shot in mac_screens:
        status, reason = recorded.get(shot, ('failed', 'The run stopped before this screen'))
        path = out / variant / f'{shot}.png'
        if status == 'captured' and path.is_file():
            captured(variant, shot, path)
        else:
            failed(variant, shot, reason or 'Not captured')

# What this run didn't take keeps what an earlier run listed.
index_path = out / 'index.json'
if index_path.is_file():
    try:
        earlier = json.loads(index_path.read_text())
        files += [f for f in earlier.get('files', []) if (f['variant'], f['screen']) not in taken]
        failures += [f for f in earlier.get('failures', []) if (f['variant'], f['screen']) not in taken]
        variants = {**earlier.get('variants', {}), **variants}
    except (ValueError, KeyError):
        pass
order = ['iphone-light', 'iphone-dark', 'iphone-ax', 'iphone-contrast', 'ipad-landscape', 'ipad-portrait', 'mac-light', 'mac-dark']
rank = lambda f: (order.index(f['variant']) if f['variant'] in order else 99, f['order'])
files.sort(key=rank)
failures.sort(key=rank)
index = {
    'generatedAt': datetime.datetime.now().astimezone().isoformat(timespec='seconds'),
    'commit': commit,
    'durationSeconds': duration,
    'iosFixtureNow': os.environ['FIXTURE_NOW'],
    'macFixtureNow': os.environ['FIXTURE_NOW'],
    'variants': {k: variants[k] for k in sorted(variants, key=lambda v: order.index(v) if v in order else 99)},
    'files': files,
    'failures': failures,
}
index_path.write_text(json.dumps(index, indent=2, ensure_ascii=False) + '\n')
for variant in ran:
    done = sum(1 for f in files if f['variant'] == variant and (variant, f['screen']) in taken)
    missing = [f['screen'] for f in failures if f['variant'] == variant and (variant, f['screen']) in taken]
    print(f'{variant}: {done} screens' + (f', {len(missing)} failed ({", ".join(missing)})' if missing else ''))
print(f'Wrote {sum(1 for f in files if (f["variant"], f["screen"]) in taken)} screenshots and {index_path} '
      f'in {duration // 60} min {duration % 60} s')
if not any((f['variant'], f['screen']) in taken for f in files):
    sys.exit('Nothing was captured')
PY
