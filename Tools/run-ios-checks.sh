#!/bin/bash
# Builds the iOS app, widget, share extension and selected test bundles unsigned, runs the unit and
# UI tests on a throwaway iOS 27 simulator, then checks the built bundles. No
# Apple account, signing or iCloud: the build is local-only
# (ICLOUD_CONTAINER_ENVIRONMENT is empty) and tests run in review sessions.
#   OPENLIST_IOS_DEVICE_TYPE   simulator device type (default iPhone 18 Pro or iPad Pro)
#   OPENLIST_IOS_DERIVED_DATA  DerivedData directory (default build/ios/DerivedData)
#   OPENLIST_SPM_DIR           shared SwiftPM checkouts (default: inside DerivedData)
#   OPENLIST_IOS_UDID          existing simulator to test on (default: a throwaway one)
#   OPENLIST_IOS_RUNTIME       simulator runtime id (default iOS 27.0; e.g. ...SimRuntime.iOS-27-2)
#   OPENLIST_IOS_PART          test partition: 1/3, 2/3, 3/3 or ipad (default: all iPhone tests)
#   OPENLIST_IOS_TEST          diagnostic run of one UI test, ClassName/testMethodName
set -euo pipefail
cd "$(dirname "$0")/.."
# The UI test classes of the first two parts, about a third of the suite's
# time each, the unit tests going with the first. The third part runs every
# other iPhone UI test class, so a new class always runs somewhere.
PART1=(ScreensUITests TaskSwipeUITests ListAppearanceUITests LaunchTests)
PART2=(InteractionUITests PaperAppearanceUITests CaptureTriageUITests TaskDueMenuUITests TaskDetailContextUITests ShellUITests
    ListsTasksUITests)
PART4=(IPadShellUITests)
# Tools/capture-screens.sh's gallery, the motion frames and the system's
# notifications, which skip themselves unless asked to capture; a skipped
# test would fail the check below, so no part runs them.
CAPTURE=(CaptureGalleryUITests MotionFramesUITests NotificationCaptureUITests)
FOCUS=${OPENLIST_IOS_TEST:-}
if [[ -n "$FOCUS" ]]; then
    if [[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ]]; then
        echo "Focused iOS tests are only available on a manual run" >&2
        exit 1
    fi
    device_part=$(python3 Tools/ios-test-focus.py "$FOCUS")
    if [[ "$device_part" == 4 ]]; then OPENLIST_IOS_PART=ipad; else OPENLIST_IOS_PART=1/3; fi
    echo "Diagnostic run of $FOCUS only"
fi
SELECT=()
BUNDLES="OpenlistiOSTests OpenlistiOSUITests"
DEFAULT_DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro
case "${OPENLIST_IOS_PART:-}" in
    "")
        for class in "${PART4[@]}" "${CAPTURE[@]}"; do SELECT+=("-skip-testing:OpenlistiOSUITests/$class"); done ;;
    1/3)
        SELECT=(-only-testing:OpenlistiOSTests)
        for class in "${PART1[@]}"; do SELECT+=("-only-testing:OpenlistiOSUITests/$class"); done ;;
    2/3)
        BUNDLES=OpenlistiOSUITests
        for class in "${PART2[@]}"; do SELECT+=("-only-testing:OpenlistiOSUITests/$class"); done ;;
    3/3)
        BUNDLES=OpenlistiOSUITests
        SELECT=(-only-testing:OpenlistiOSUITests)
        for class in "${PART1[@]}" "${PART2[@]}" "${PART4[@]}" "${CAPTURE[@]}"; do SELECT+=("-skip-testing:OpenlistiOSUITests/$class"); done ;;
    ipad)
        BUNDLES=OpenlistiOSUITests
        for class in "${PART4[@]}"; do SELECT+=("-only-testing:OpenlistiOSUITests/$class"); done
        DEFAULT_DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M5-12GB ;;
    *) echo "OPENLIST_IOS_PART must be 1/3, 2/3, 3/3 or ipad" >&2; exit 1 ;;
esac
if [[ -n "$FOCUS" ]]; then
    BUNDLES=OpenlistiOSUITests
    SELECT=("-only-testing:OpenlistiOSUITests/$FOCUS")
fi
RUNTIME=${OPENLIST_IOS_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-0}
DEVICE_TYPE=${OPENLIST_IOS_DEVICE_TYPE:-$DEFAULT_DEVICE_TYPE}
OUT=build/ios
DERIVED=${OPENLIST_IOS_DERIVED_DATA:-$OUT/DerivedData}
xcrun simctl list runtimes | grep -q "$RUNTIME" || {
    echo "The iOS 27 simulator runtime is missing. Install it with: xcodebuild -downloadPlatform iOS" >&2
    exit 1
}
rm -rf "$OUT/Tests.xcresult" "$OUT/Restoration.xcresult"
mkdir -p "$OUT"
SCHEME=OpenlistiOS
UI_SCHEME=
if [[ "${GITHUB_ACTIONS:-}" == true && "$BUNDLES" == OpenlistiOSUITests ]]; then
    # Only part 1 needs the hosted unit bundle. Build the other CI parts
    # from a disposable user scheme so the checked-in scheme stays intact.
    SCHEME=OpenlistiOSUI-$$
    UI_SCHEME="openlist.xcodeproj/xcuserdata/$(id -un).xcuserdatad/xcschemes/$SCHEME.xcscheme"
    python3 Tools/ios-test-focus.py --ui-scheme "$UI_SCHEME"
    trap 'rm -f "$UI_SCHEME"' EXIT
fi
UDID=${OPENLIST_IOS_UDID:-}
COMMON=(-project openlist.xcodeproj -scheme "$SCHEME" -configuration Debug
    -derivedDataPath "$DERIVED"
    -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates
    CODE_SIGNING_ALLOWED=NO ICLOUD_CONTAINER_ENVIRONMENT=)
if [[ -n "$UDID" ]]; then
    COMMON+=(-destination "id=$UDID")
else
    # The native simulator build can run on a replacement device too.
    COMMON+=(-destination 'generic/platform=iOS Simulator' "ARCHS=$(uname -m)")
fi
if [[ -n "${OPENLIST_SPM_DIR:-}" ]]; then COMMON+=(-clonedSourcePackagesDirPath "$OPENLIST_SPM_DIR"); fi
SECONDS=0
xcodebuild "${COMMON[@]}" build-for-testing > "$OUT/build.log" 2>&1 || { tail -100 "$OUT/build.log"; exit 1; }
echo "Built the app and its tests in $((SECONDS / 60)) min $((SECONDS % 60)) s"
if [[ -n "$UI_SCHEME" ]]; then
    rm -f "$UI_SCHEME"
    trap - EXIT
fi
# From the build's .xctestrun, as the project would have xcodebuild resolve
# its Swift packages again at every launch of the app.
XCTESTRUN=
for product in "$DERIVED"/Build/Products/"${SCHEME}"_*.xctestrun; do
    if [[ -f "$product" && ( -z "$XCTESTRUN" || "$product" -nt "$XCTESTRUN" ) ]]; then
        XCTESTRUN=$product
    fi
done
[[ -n "$XCTESTRUN" ]] || { echo "No .xctestrun found in $DERIVED/Build/Products" >&2; exit 1; }

# On the three-core CI runners a simulator boot during compilation slowed
# builds from two minutes to sixteen. Only create a device after the build.
bounded_simctl() {
    # The hosted Xcode image does not always include a timeout utility.
    python3 - "$@" <<'PY'
import subprocess, sys
try:
    result = subprocess.run(['xcrun', 'simctl', *sys.argv[2:]], timeout=int(sys.argv[1]))
except subprocess.TimeoutExpired:
    print(f'simctl {sys.argv[2]} timed out after {sys.argv[1]} seconds', file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode)
PY
}
discard_simulator() {
    [[ -n "$UDID" ]] || return 0
    bounded_simctl 30 shutdown "$UDID" >/dev/null 2>&1 || true
    bounded_simctl 30 delete "$UDID" >/dev/null 2>&1 || true
}
boot_simulator() {
    UDID=$(bounded_simctl 60 create "Openlist iOS Checks $$" "$DEVICE_TYPE" "$RUNTIME") || return 1
    bounded_simctl 300 bootstatus "$UDID" -b >> "$OUT/boot.log" 2>&1
}
REPLACED=0
replace_simulator() {
    REPLACED=1
    echo "Simulator unavailable before testing, trying one fresh device" | tee -a "$OUT/boot.log"
    discard_simulator
    boot_simulator || { tail -20 "$OUT/boot.log"; exit 1; }
}
if [[ -z "$UDID" ]]; then
    trap discard_simulator EXIT
    SECONDS=0
    : > "$OUT/boot.log"
    boot_simulator || replace_simulator
    echo "Booted the simulator in $((SECONDS / 60)) min $((SECONDS % 60)) s"
fi
# The scheme marks the UI tests serial; turning parallel testing off also
# avoids cloning the simulator for the unit tests.
# A test that fails is run once more, as a loaded runner can time out
# driving the simulator; one that fails twice fails the check. The result
# bundle has what a failure needs, so no sysdiagnose (ten minutes a failure).
SECONDS=0
# Foreground terminations after typing can discard the simulator's saved
# scene. Exercise SpringBoard restoration first on the fresh CI phone, before
# the normal fixture relaunches. Both invocations reuse the same build.
SED_BUFFER=-l
if [[ "$OSTYPE" == linux* ]]; then SED_BUFFER=-u; fi  # GNU sed on the scope runner
run_tests() {
    local bundle=$1
    shift
    # The build is unsigned: the system resolves none of the widget
    # extension's App Intents, so WidgetsUITests expects the control's crash
    # and the List's empty preview here, and nowhere else.
    TEST_RUNNER_OPENLIST_UNSIGNED_WIDGETS=1 xcodebuild -xctestrun "$XCTESTRUN" -destination "id=$UDID" "$@" \
        -parallel-testing-enabled NO -retry-tests-on-failure -test-iterations 2 \
        -collect-test-diagnostics never \
        -resultBundlePath "$OUT/$bundle.xcresult" test-without-building 2>&1 | tee -a "$OUT/test.log" \
        | { grep --line-buffered -E "^Test Case .*(passed|failed) \(|: error: -\[" || true; } \
        | sed "$SED_BUFFER" -E "s/^Test Case '-\[[A-Za-z]+\.([A-Za-z]+) ([A-Za-z0-9_]+)\]' /\1.\2 /" \
        || {
            # A device can disappear between bootstatus and xcodebuild.
            # Never replace a caller's device or repeat a started test.
            if [[ -z "${OPENLIST_IOS_UDID:-}" && "$REPLACED" == 0 ]] &&
                grep -Eq '^xcodebuild: error: (Unable to find a destination matching|Timed out waiting for all destinations matching)' "$OUT/test.log" &&
                ! grep -Eq '^Test (Case|Suite) |Running tests\.\.\.' "$OUT/test.log"; then
                replace_simulator
                rm -rf "$OUT/$bundle.xcresult"
                run_tests "$bundle" "$@"
                return
            fi
            tail -100 "$OUT/test.log"
            echo "Test run failed after $SECONDS seconds"
            # Show selectors even when the tail contains only passing cases.
            # On an infrastructure failure there may be no readable bundle.
            if xcrun xcresulttool get test-results tests --path "$OUT/$bundle.xcresult" --compact > "$OUT/failure.json"; then
                python3 Tools/ios-test-focus.py --failed "$OUT/failure.json"
            fi
            return 1
        }
}

: > "$OUT/test.log"
RESTORATION=OpenlistiOSUITests/NavigationUITests/testThePlaceComesBackAfterTheSystemEndsTheApp
case "${OPENLIST_IOS_PART:-}" in
    ""|3/3)
        run_tests Restoration "-only-testing:$RESTORATION"
        xcrun xcresulttool get test-results tests --path "$OUT/Restoration.xcresult" --compact > "$OUT/restoration.json"
        SELECT+=("-skip-testing:$RESTORATION")
        ;;
esac
run_tests Tests "${SELECT[@]}"
echo "Ran ${FOCUS:-the tests${OPENLIST_IOS_PART:+ of part $OPENLIST_IOS_PART}} in $((SECONDS / 60)) min $((SECONDS % 60)) s"
xcrun xcresulttool get test-results tests --path "$OUT/Tests.xcresult" --compact > "$OUT/tests.json"
APP="$DERIVED/Build/Products/Debug-iphonesimulator/OpenlistiOS.app"
python3 - "$APP" "$OUT/tests.json" "$BUNDLES" "${OPENLIST_IOS_PART:-}" "$FOCUS" <<'PY'
import json, plistlib, sys
from pathlib import Path
app, results = Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text())
def require(ok, message):
    if not ok:
        raise SystemExit('iOS checks failed: ' + message)

def cases(node):
    if node.get('nodeType') == 'Test Case':
        return [node]
    return [case for child in node.get('children', []) for case in cases(child)]
bundles = {node['name']: node for plan in results['testNodes'] for node in plan.get('children', [])
           if node.get('nodeType', '').endswith('test bundle')}
def repetitions(case):
    return [child for child in case.get('children', []) if child.get('nodeType') == 'Repetition']
# Passed, or passed on the run it was given after failing once. An expected
# failure counts only in WidgetsUITests, whose unsigned App Intents
# (OPENLIST_UNSIGNED_WIDGETS above) it matches narrowly; anywhere else it
# fails the check, so a new XCTExpectFailure can't quietly pass.
EXPECTS_FAILURES = 'WidgetsUITests/'
def succeeded(case):
    runs = repetitions(case)
    ok = ('Passed', 'Expected Failure') if (case.get('nodeIdentifier') or '').startswith(EXPECTS_FAILURES) else ('Passed',)
    return case.get('result') in ok or (bool(runs) and runs[-1].get('result') in ok)
if sys.argv[4] in ('', '3/3'):
    restoration = json.loads(Path(sys.argv[2]).with_name('restoration.json').read_text())
    isolated = [case for plan in restoration['testNodes'] for case in cases(plan)]
    require(len(isolated) == 1 and isolated[0]['name'].split('(')[0] == 'testThePlaceComesBackAfterTheSystemEndsTheApp'
            and succeeded(isolated[0]), 'the isolated scene restoration test must pass')
passed = 0
retried = []
for name in sys.argv[3].split():
    ran = cases(bundles[name]) if name in bundles else []
    if sys.argv[5]:
        require([case.get('nodeIdentifier', '').split('(')[0] for case in ran] == [sys.argv[5]],
                f'expected only {sys.argv[5]} in the diagnostic result')
    require(ran and all(succeeded(case) for case in ran), f'{name} ran no tests or did not pass')
    passed += len(ran)
    retried += [case.get('nodeIdentifier') or case['name'] for case in ran if len(repetitions(case)) > 1]
# Each needed its second run: a flaky test, to be made deterministic.
for case in retried:
    print(f'Passed only on its second run: {case}')
for name in sys.argv[3].split():
    for case in cases(bundles.get(name, {})):
        runs = repetitions(case)
        if case.get('result') == 'Expected Failure' or (runs and runs[-1].get('result') == 'Expected Failure'):
            print(f'An expected failure (unsigned widgets): {case.get("nodeIdentifier") or case["name"]}')

info = plistlib.loads((app / 'Info.plist').read_bytes())
require(info['CFBundleIdentifier'] == 'solimanali.openlist.ios', 'app identifier')
require(info.get('CFBundleDisplayName') == 'Openlist', 'display name')
require(info.get('MinimumOSVersion') == '27.0', 'iOS 27 deployment target')
require(info.get('UIDeviceFamily') == [1, 2], 'iPhone and iPad device families')
orientations = info.get('UISupportedInterfaceOrientations~iphone', info.get('UISupportedInterfaceOrientations'))
require(orientations == ['UIInterfaceOrientationPortrait'], 'iPhone portrait orientation')
require(set(info.get('UISupportedInterfaceOrientations~ipad', [])) == {
    'UIInterfaceOrientationPortrait', 'UIInterfaceOrientationPortraitUpsideDown',
    'UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight',
}, 'iPad supports all orientations')
require(not info.get('UIRequiresFullScreen', False), 'iPad supports window resizing')
require(info.get('UIApplicationSceneManifest', {}).get('UIApplicationSupportsMultipleScenes') is False,
        'the library navigator and undo manager belong to one window')
require('remote-notification' in info.get('UIBackgroundModes', []), 'CloudKit pushes need remote-notification')
require(info.get('NSSupportsLiveActivities') is True, 'Live Activities')
require(bool(info.get('NSCalendarsFullAccessUsageDescription')), 'calendar usage description')
require(info.get('ITSAppUsesNonExemptEncryption') is False, 'export compliance')
require(info.get('CFBundleURLTypes', [{}])[0].get('CFBundleURLSchemes') == ['openlist'], 'item-link scheme')
# An unsigned build has no CloudKit entitlement, so it must not ask for CloudKit.
require(info.get('OpenlistICloudEnvironment') == '', 'unsigned builds must run local-only')
require('OpenlistReviewSession' not in info and 'OpenlistDevelopment' not in info, 'no review or Dev markers')
require((app / 'PrivacyInfo.xcprivacy').is_file(), 'privacy manifest')
icon = info.get('CFBundleIcons', {}).get('CFBundlePrimaryIcon', {}).get('CFBundleIconName')
require((app / 'Assets.car').is_file() and icon == 'Openlist', 'app icon')
ipad_icon = info.get('CFBundleIcons~ipad', {}).get('CFBundlePrimaryIcon', {}).get('CFBundleIconName')
require(ipad_icon == 'Openlist', 'iPad app icon')

widget = app / 'PlugIns/OpenlistiOSWidget.appex'
winfo = plistlib.loads((widget / 'Info.plist').read_bytes())
require(winfo['CFBundleIdentifier'] == 'solimanali.openlist.ios.widget', 'widget identifier')
require(winfo.get('UIDeviceFamily') == [1, 2], 'widget iPhone and iPad device families')
require(winfo['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension', 'WidgetKit extension')
require((widget / 'PrivacyInfo.xcprivacy').is_file(), 'widget resources')
share = app / 'PlugIns/OpenlistiOSShare.appex'
sinfo = plistlib.loads((share / 'Info.plist').read_bytes())
require(sinfo['CFBundleIdentifier'] == 'solimanali.openlist.ios.share', 'share extension identifier')
require(sinfo.get('UIDeviceFamily') == [1, 2], 'share extension iPhone and iPad device families')
require(sinfo['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.share-services', 'Share sheet extension')
require(sinfo['NSExtension']['NSExtensionPrincipalClass'] == 'OpenlistiOSShare.ShareViewController', 'share extension entry point')
rule = sinfo['NSExtension']['NSExtensionAttributes']['NSExtensionActivationRule']
require(rule.get('NSExtensionActivationSupportsText') is True and rule.get('NSExtensionActivationSupportsWebURLWithMaxCount') == 1,
        'shares text and a web link')
require((share / 'PrivacyInfo.xcprivacy').is_file(), 'share extension privacy manifest')
# build-for-testing also copies the hosted unit tests into PlugIns.
require(sorted(p.name for p in (app / 'PlugIns').glob('*.appex')) == ['OpenlistiOSShare.appex', 'OpenlistiOSWidget.appex'],
        'only the widget and the share extension are embedded')
again = f' ({len(retried)} on a second run)' if retried else ''
print(f'{passed} iOS tests passed{again}. Verified the app, widget and share extension for iPhone and iPad.')
PY
