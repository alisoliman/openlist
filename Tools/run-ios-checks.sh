#!/bin/bash
# Builds the iOS app, widget, share extension and selected test bundles unsigned, runs the unit and
# UI tests on a throwaway iOS 27 simulator after verifying the built bundles. No
# Apple account, signing or iCloud: the build is local-only
# (ICLOUD_CONTAINER_ENVIRONMENT is empty) and tests run in review sessions.
# CI builds once with --build-for-testing, then uses --test-without-building
# on each device with the same Build/Products directory.
#   OPENLIST_IOS_DEVICE_TYPE   simulator device type (default iPhone 18 Pro or iPad Pro)
#   OPENLIST_IOS_DERIVED_DATA  DerivedData directory (default build/ios/DerivedData)
#   OPENLIST_SPM_DIR           shared SwiftPM checkouts (default: inside DerivedData)
#   OPENLIST_IOS_UDID          existing simulator to test on (default: a throwaway one)
#   OPENLIST_IOS_RUNTIME       simulator runtime id (default iOS 27.0; e.g. ...SimRuntime.iOS-27-2)
#   OPENLIST_IOS_PART          test partition: 1/3, 2/3, 3/3 or ipad (default: all iPhone tests)
#   OPENLIST_IOS_TEST          run only these, with spaces between them: UI test classes, ClassName/testMethodName
#                              and unit, for the unit tests. On GitHub one ClassName/testMethodName, in a manual run
#   OPENLIST_IOS_START_LIMIT   seconds in which a test must start (default 900; 1200 on CI or with a UDID)
# Tools/ios-simulator.sh has two more, for a nearly full disk and for other simulators.
set -euo pipefail
cd "$(dirname "$0")/.."
MODE=${1:-}
case "$MODE" in
    ""|--build-for-testing|--test-without-building) ;;
    *) echo "Usage: $0 [--build-for-testing|--test-without-building]" >&2; exit 2 ;;
esac
# The UI test classes of the first two parts, about a third of the suite's
# time each, the unit tests going with the first. The third part runs every
# other iPhone UI test class, so a new class always runs somewhere.
PART1=(ScreensUITests TaskSwipeUITests ListAppearanceUITests LaunchTests TaskDueMenuUITests)
PART2=(InteractionUITests PaperAppearanceUITests CaptureTriageUITests TaskDetailContextUITests ShellUITests
    ListsTasksUITests)
PART4=(IPadShellUITests)
# Tools/capture-screens.sh's gallery, the motion frames and the system's
# notifications, which skip themselves unless asked to capture; a skipped
# test would fail the check below, so no part runs them.
CAPTURE=(CaptureGalleryUITests MotionFramesUITests NotificationCaptureUITests)
FOCUS=${OPENLIST_IOS_TEST:-}
FIRST=''  # What runs by itself before the rest: units, restoration or both. Each step says why.
if [[ -n "$FOCUS" ]]; then
    if [[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ]]; then
        echo "Focused iOS tests are only available on a manual run" >&2
        exit 1
    fi
    # GitHub runs one test, your own Mac a list.
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then python3 Tools/ios-test-focus.py "$FOCUS" > /dev/null; fi
    CHOSEN=$(python3 Tools/ios-test-focus.py --list "$FOCUS")
    read -r OPENLIST_IOS_PART FIRST <<< "$CHOSEN"
    echo "Diagnostic run of $FOCUS only"
fi
SELECT=()
BUNDLES="OpenlistiOSTests OpenlistiOSUITests"
DEFAULT_DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro
case "${OPENLIST_IOS_PART:-}" in
    "")
        FIRST="units restoration"
        for class in "${PART4[@]}" "${CAPTURE[@]}"; do SELECT+=("-skip-testing:OpenlistiOSUITests/$class"); done ;;
    1/3)
        SELECT=(-only-testing:OpenlistiOSTests)
        for class in "${PART1[@]}"; do SELECT+=("-only-testing:OpenlistiOSUITests/$class"); done ;;
    2/3)
        BUNDLES=OpenlistiOSUITests
        for class in "${PART2[@]}"; do SELECT+=("-only-testing:OpenlistiOSUITests/$class"); done ;;
    3/3)
        FIRST=restoration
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
    { read -r _; read -r -a SELECT; read -r BUNDLES; } <<< "$CHOSEN"
fi
RUNTIME=${OPENLIST_IOS_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-0}
DEVICE_TYPE=${OPENLIST_IOS_DEVICE_TYPE:-$DEFAULT_DEVICE_TYPE}
OUT=build/ios
DERIVED=${OPENLIST_IOS_DERIVED_DATA:-$OUT/DerivedData}
mkdir -p "$OUT"
SCHEME=OpenlistiOS
build_for_testing() {
    local flags=(-project openlist.xcodeproj -scheme "$SCHEME" -configuration Debug
        -destination "$1" -derivedDataPath "$DERIVED"
        -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates
        CODE_SIGNING_ALLOWED=NO ICLOUD_CONTAINER_ENVIRONMENT=)
    if [[ -n "${OPENLIST_SPM_DIR:-}" ]]; then flags+=(-clonedSourcePackagesDirPath "$OPENLIST_SPM_DIR"); fi
    if [[ $1 == generic/* ]]; then flags+=("ARCHS=$(uname -m)"); fi
    source Tools/local-build.sh
    flags+=(${LOCAL_BUILD[@]+"${LOCAL_BUILD[@]}"})
    SECONDS=0
    xcodebuild "${flags[@]}" build-for-testing > "$OUT/build.log" 2>&1 || { tail -100 "$OUT/build.log"; exit 1; }
    echo "Built the app and its tests in $((SECONDS / 60)) min $((SECONDS % 60)) s"
    python3 Tools/verify-ios-build.py "$DERIVED/Build/Products/Debug-iphonesimulator/OpenlistiOS.app"
}

if [[ "$MODE" == --build-for-testing ]]; then
    # A single CI job running only UI tests can omit the hosted unit bundle.
    # Shared CI builds and local builds keep both bundles for later runs.
    if [[ ${GITHUB_ACTIONS:-} == true && "$BUNDLES" == OpenlistiOSUITests ]]; then
        SCHEME=OpenlistiOSUI-$$
        UI_SCHEME="openlist.xcodeproj/xcuserdata/$(id -un).xcuserdatad/xcschemes/$SCHEME.xcscheme"
        python3 Tools/ios-test-focus.py --ui-scheme "$UI_SCHEME"
        trap 'rm -f "$UI_SCHEME"' EXIT
    fi
    build_for_testing 'generic/platform=iOS Simulator'
    # Decide on the machine that did the build, before scheduling any other Macs.
    # This particular image runs out of memory after boot (actions/runner-images#15553).
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        if [[ ${ImageVersion:-} == 20261216.0451* && -z "$FOCUS" && ${OPENLIST_TRY_SIMULATORS:-} != true ]]; then
            echo "simulator=no" >> "$GITHUB_OUTPUT"
            echo "::warning title=Build only::Image $ImageVersion has a simulator issue (actions/runner-images#15553). Run CI manually with try_simulators or run ./Tools/run-ios-checks.sh locally."
        else
            echo "simulator=yes" >> "$GITHUB_OUTPUT"
        fi
    fi
    exit 0
fi
grep -Fq "$RUNTIME" <<< "$(xcrun simctl list runtimes)" || {
    echo "The iOS 27 simulator runtime is missing. Install it with: xcodebuild -downloadPlatform iOS" >&2
    exit 1
}
# Before the build: compiling beside another run's simulator slows both, and
# after a long wait this build would be of old sources. A run that only builds
# has ended above, as it uses no simulator.
source Tools/ios-simulator.sh
take_simulator_turn "$OUT/test.log"
rm -rf "$OUT/Units.xcresult" "$OUT/Tests.xcresult" "$OUT/Restoration.xcresult" "$OUT/Startup.xcresult"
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
# Creation, boot and connection to the test runner share one replacement.
replaced=0
UDID=${OPENLIST_IOS_UDID:-}
create_simulator() {
    local device
    device=$(bounded_simctl 60 create "Openlist iOS Checks $$" "$DEVICE_TYPE" "$RUNTIME") || return 1
    [[ -n "$device" ]] || return 1
    UDID=$device
}
discard_simulator() {
    [[ -n "$UDID" ]] || return 0
    bounded_simctl 30 shutdown "$UDID" >/dev/null 2>&1 || true
    bounded_simctl 30 delete "$UDID" >/dev/null 2>&1 || true
    UDID=
}
replace_simulator() {
    if (( replaced )); then tail -20 "$OUT/boot.log"; exit 1; fi
    replaced=1
    echo "::warning::Simulator unavailable before testing. Trying one fresh device." | tee -a "$OUT/boot.log"
    discard_simulator
    create_simulator
}
boot_simulator() {
    until bounded_simctl 300 bootstatus "$UDID" -b >> "$OUT/boot.log" 2>&1; do
        replace_simulator
    done
}
# A caller's simulator is already booted and stays under their control.
if [[ -z "$UDID" ]]; then
    : > "$OUT/boot.log"
    trap discard_simulator EXIT
    create_simulator || replace_simulator
fi
if [[ "$MODE" != --test-without-building ]]; then build_for_testing "id=$UDID"; fi
# From the build's .xctestrun, as the project would have xcodebuild resolve
# its Swift packages again at every launch of the app.
XCTESTRUN=
for product in "$DERIVED"/Build/Products/*.xctestrun; do
    if [[ -f "$product" && ( -z "$XCTESTRUN" || "$product" -nt "$XCTESTRUN" ) ]]; then
        XCTESTRUN=$product
    fi
done
[[ -n "$XCTESTRUN" ]] || { echo "No .xctestrun found in $DERIVED/Build/Products" >&2; exit 1; }
if [[ -z "${OPENLIST_IOS_UDID:-}" ]]; then
    # Booted after the build, not before or beside it: on CI's three-core
    # runners a booting or freshly booted simulator slowed the build from
    # two minutes to as many as sixteen.
    SECONDS=0
    boot_simulator
    echo "Booted the simulator in $((SECONDS / 60)) min $((SECONDS % 60)) s"
fi
# The scheme marks the UI tests serial; turning parallel testing off also
# avoids cloning the simulator for the unit tests.
# A test that fails is run once more, as a loaded runner can time out
# driving the simulator; one that fails twice fails the check. The result
# bundle has what a failure needs, so no sysdiagnose (ten minutes a failure).
# A test that runs for ten minutes hangs. xcodebuild ends the process that would
# have run it again and goes on with the next one, so the check fails.
SECONDS=0
# A failed connection can leave a booted simulator unusable. Only replace
# our own device, once, before the first suite of the whole run starts, or when
# ios-test-run.py ended an invocation (124) before any of its tests started.
# A crash in app or test code is never a reason to run the suite again. Nor is
# a nearly full disk, for which take_simulator_turn stops the tests.
lost_simulator() {
    [[ -z "${OPENLIST_IOS_UDID:-}" && $replaced == 0 ]] || return 1
    if (( $1 == 124 )); then return 0; fi
    if grep -Eq -e '^[[:space:]]*Test (Case|Suite) |Test run started|◇ (Test|Suite) |: error: -\[' \
        -e 'Stopped the tests when the disk' "$OUT/test.log"; then
        return 1
    fi
    grep -Fq -e 'The test runner hung before establishing connection.' \
        -e 'The test runner crashed while preparing to run tests: OpenlistiOSUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]' \
        -e 'xcodebuild: error: Unable to find a destination matching' \
        -e 'xcodebuild: error: Timed out waiting for all destinations matching' "$OUT/test.log"
}
# Foreground terminations after typing can discard the simulator's saved
# scene. Exercise SpringBoard restoration first on the fresh CI phone, before
# the normal fixture relaunches. All invocations reuse the same build.
run_tests() {
    local bundle=$1
    shift
    # Keep case progress visible with BSD sed on macOS and GNU sed in the pipeline tests.
    local buffer=-l
    if [[ $OSTYPE == linux* ]]; then buffer=-u; fi
    # Unsigned widgets can't resolve their configuration intents. Only the
    # Say tasks control has a matching expected crash. Skip review screenshots
    # unless an explicit export folder was provided. Keep failure diagnostics.
    TEST_RUNNER_OPENLIST_SKIP_REVIEW_SHOTS=1 TEST_RUNNER_OPENLIST_UNSIGNED_WIDGETS=1 \
        python3 Tools/ios-test-run.py xcodebuild -xctestrun "$XCTESTRUN" -destination "id=$UDID" "$@" \
        -parallel-testing-enabled NO -retry-tests-on-failure -test-iterations 2 \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600 \
        -collect-test-diagnostics never \
        -resultBundlePath "$OUT/$bundle.xcresult" test-without-building 2>&1 | tee -a "$OUT/test.log" \
        | { grep --line-buffered -E "^Test Case .*(passed|failed) \(|exceeded execution time|Time limit was exceeded|: error: -\[|, so xcodebuild was stopped" || true; } \
        | sed "$buffer" -E "s/^Test Case '-\[[A-Za-z]+\.([A-Za-z]+) ([A-Za-z0-9_]+)\]' /\1.\2 /" \
        || {
            local status=$?
            if lost_simulator "$status"; then
                if [[ -d "$OUT/$bundle.xcresult" ]]; then mv "$OUT/$bundle.xcresult" "$OUT/Startup.xcresult"; fi
                replace_simulator
                boot_simulator
                run_tests "$bundle" "$@"
                return
            fi
            tail -100 "$OUT/test.log"
            if (( status == 124 )); then
                echo "These tests did not run: try again when the Mac is less busy, allow more seconds with OPENLIST_IOS_START_LIMIT, or check whether the app hangs as it opens.${OPENLIST_IOS_UDID:+ It can also help to remove the app from that simulator, or to leave out OPENLIST_IOS_UDID and test on a new one.}"
                return 1
            fi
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
# A full run, or a list with both kinds, starts with the unit tests: after a UI test
# the app can open without them, and they never start. Then the app goes, as the
# restoration test needs a phone it hasn't been on, unless the simulator is the caller's.
if [[ "$FIRST" == *units* ]]; then
    echo "Running the unit tests first. The UI tests follow only if they pass."
    run_tests Units -only-testing:OpenlistiOSTests
    xcrun xcresulttool get test-results tests --path "$OUT/Units.xcresult" --compact > "$OUT/units.json"
    if [[ -z "${OPENLIST_IOS_UDID:-}" ]]; then xcrun simctl uninstall "$UDID" solimanali.openlist.ios; fi
    SELECT+=(-skip-testing:OpenlistiOSTests)
fi
RESTORATION=OpenlistiOSUITests/NavigationUITests/testThePlaceComesBackAfterTheSystemEndsTheApp
case "$FIRST" in
    *restoration*)
        run_tests Restoration "-only-testing:$RESTORATION"
        xcrun xcresulttool get test-results tests --path "$OUT/Restoration.xcresult" --compact > "$OUT/restoration.json"
        SELECT+=("-skip-testing:$RESTORATION")
        ;;
esac
run_tests Tests "${SELECT[@]}"
echo "Ran ${FOCUS:-the tests${OPENLIST_IOS_PART:+ of part $OPENLIST_IOS_PART}} in $((SECONDS / 60)) min $((SECONDS % 60)) s"
xcrun xcresulttool get test-results tests --path "$OUT/Tests.xcresult" --compact > "$OUT/tests.json"
RESULTS=()
for step in $FIRST tests; do RESULTS+=("$OUT/$step.json"); done
python3 - "$OUT/tests.json" "$BUNDLES" "$FIRST" "$FOCUS" <<'PY' || { python3 Tools/ios-test-focus.py --failed "${RESULTS[@]}"; exit 1; }
import json, sys
from pathlib import Path
results = json.loads(Path(sys.argv[1]).read_text())
if 'units' in sys.argv[3]:
    # They have a result of their own.
    results['testNodes'] += json.loads(Path(sys.argv[1]).with_name('units.json').read_text())['testNodes']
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
def result(case):
    return (repetitions(case) or [case])[-1].get('result')
def succeeded(case):
    if result(case) == 'Expected Failure':
        return (case.get('nodeIdentifier') or '').split('(')[0] == 'WidgetsUITests/testSayTasksControl'
    return result(case) == 'Passed'

checked, isolated = [], []
if 'restoration' in sys.argv[3]:
    restoration = json.loads(Path(sys.argv[1]).with_name('restoration.json').read_text())
    isolated = [case for plan in restoration['testNodes'] for case in cases(plan)]
    require(len(isolated) == 1 and isolated[0]['name'].split('(')[0] == 'testThePlaceComesBackAfterTheSystemEndsTheApp'
            and result(isolated[0]) == 'Passed', 'the isolated scene restoration test must pass')
    checked.extend(isolated)
names = sys.argv[4].split()
if names:
    # Every name needs a test that ran, and every test that ran its name or its class's.
    # The restoration test doesn't count for its class, whose other tests run later.
    last = cases(bundles.get('OpenlistiOSUITests', {}))
    classes = {case['nodeIdentifier'].split('/')[0] for case in last}
    tests = {case['nodeIdentifier'].split('(')[0] for case in isolated + last}
    tests |= {'unit'} if 'OpenlistiOSTests' in bundles else set()
    missing = ' '.join(name for name in names if name not in tests | classes)
    require(not missing, f'no test ran for {missing}. To build again and run only that: '
            f'OPENLIST_IOS_TEST="{missing}" ./Tools/run-ios-checks.sh')
    require(all(test in names or test.split('/')[0] in names for test in tests),
            f'expected only {sys.argv[4]} in the diagnostic result')
for name in sys.argv[2].split():
    ran = cases(bundles[name]) if name in bundles else []
    require(ran and all(succeeded(case) for case in ran), f'{name} ran no tests or did not pass')
    checked.extend(ran)

retried = expected = 0
for case in checked:
    identifier = case.get('nodeIdentifier') or case['name']
    if result(case) == 'Expected Failure':
        expected += 1
        print(f'An expected failure (unsigned widgets): {identifier}')
    elif len(repetitions(case)) > 1:
        retried += 1
        print(f'Passed only on its second run: {identifier}')
print(f"{len(checked)} iOS tests completed. {retried} passed on retry, {expected} expected failure{'s' if expected != 1 else ''}.")
if names:
    print(f'Partial run: only these tests ran ({len(checked)}): {sys.argv[4]}')
PY
