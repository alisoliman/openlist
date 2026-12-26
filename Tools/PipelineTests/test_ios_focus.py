"""Focused dispatch must select a real test, never shrink normal CI coverage."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
IPAD = 'IPadShellUITests/testDraggingARowOntoTodayAndACalendarDay'
IPHONE = 'NavigationUITests/testThePlaceComesBackAfterTheSystemEndsTheApp'


def focus(*args):
    return subprocess.run([sys.executable, TOOLS / 'ios-test-focus.py', *args],
                          capture_output=True, text=True)


class FocusedIOSTests(unittest.TestCase):
    def test_selects_one_device_for_a_real_test(self):
        self.assertEqual(focus(IPAD).stdout, '4\n')
        self.assertEqual(focus(IPHONE).stdout, '1\n')

    def test_no_unknown_skipped_or_multiple_targets(self):
        for selector in ['', '../' + IPAD, IPAD + '\n' + IPHONE, IPAD + 'Missing',
                         'NotInAppTests/testFoo', 'MotionFramesUITests/testLiftedRowPutDownAfterTomorrow']:
            with self.subTest(selector=selector):
                result = focus(selector)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(result.stdout)

    def test_normal_ci_cannot_select_one_test(self):
        env = dict(os.environ, GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='pull_request',
                   OPENLIST_IOS_TEST=IPAD, PATH='/usr/bin:/bin')
        result = subprocess.run(['bash', TOOLS / 'run-ios-checks.sh'], env=env, text=True, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('only available on a manual run', result.stderr)

    def run_fixture(self, part, selector='', udid='', mode='missing'):
        # The fake tools never use Xcode or touch a real simulator. Even a
        # successful launch returns an empty result, which must fail validation.
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        (root / 'Tools').mkdir()
        for name in ('run-ios-checks.sh', 'ios-test-focus.py'):
            shutil.copy(TOOLS / name, root / 'Tools')
        (root / 'OpenlistiOSUITests').symlink_to(TOOLS.parent / 'OpenlistiOSUITests')
        scheme = Path('openlist.xcodeproj/xcshareddata/xcschemes/OpenlistiOS.xcscheme')
        (root / scheme).parent.mkdir(parents=True)
        shutil.copy(TOOLS.parent / scheme, root / scheme)
        (root / 'xcrun').write_text('''#!/bin/bash
echo "$*" >> calls
case "$1 $2" in
    "simctl list") echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
    "simctl create") echo "device-$(grep -c 'simctl create' calls)" ;;
    "simctl bootstatus") [[ "$MODE" != boot || "$3" != device-1 ]] || exit 124 ;;
    "xcresulttool get") echo '{"testNodes":[]}' ;;
esac
''')
        (root / 'xcodebuild').write_text('''#!/bin/bash
echo "$*" >> calls
if [[ "$1" == -xctestrun ]]; then
    [[ "$MODE" == empty ]] && exit 0
    [[ "$MODE" == started ]] && echo "Test Case 'testApp' started"
    echo 'xcodebuild: error: Unable to find a destination matching the provided destination specifier:'
    exit 70
fi
if [[ "$4" != OpenlistiOS ]]; then
    cp openlist.xcodeproj/xcuserdata/*/xcschemes/"$4.xcscheme" generated.xcscheme || exit 1
fi
mkdir -p build/ios/DerivedData/Build/Products
touch "build/ios/DerivedData/Build/Products/${4}_iphonesimulator27.2-arm64.xctestrun"
''')
        # Reproduce the hosted Xcode runner even on hosts with coreutils.
        (root / 'timeout').write_text('#!/bin/sh\nexit 127\n')
        for name in ('xcrun', 'xcodebuild', 'timeout'):
            (root / name).chmod(0o755)
        env = dict(os.environ, GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='workflow_dispatch',
                   OPENLIST_IOS_TEST=selector, OPENLIST_IOS_PART=part, OPENLIST_IOS_UDID=udid,
                   OPENLIST_IOS_DERIVED_DATA='', MODE=mode, PATH=f'{root}:' + os.environ['PATH'])
        result = subprocess.run(['bash', 'Tools/run-ios-checks.sh'], cwd=root, env=env,
                                capture_output=True, text=True, timeout=15)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((root / scheme).read_bytes(), (TOOLS.parent / scheme).read_bytes())
        self.assertEqual(list((root / 'openlist.xcodeproj/xcuserdata').rglob('*.xcscheme')), [])
        self.calls = (root / 'calls').read_text().splitlines()
        self.build, = [line for line in self.calls if line.startswith('-project')]
        self.launches = [line for line in self.calls if line.startswith('-xctestrun')]
        self.generated = root / 'generated.xcscheme'
        return result

    def test_runner_passes_only_the_requested_selector_to_xcode(self):
        for part, selector, expected in [('ipad', '', 'IPadShellUITests'), ('ipad', IPAD, IPAD),
                                         ('1/3', IPHONE, IPHONE)]:
            self.run_fixture(part, selector, udid='caller')
            call, = self.launches
            self.assertEqual([arg for arg in call.split() if arg.startswith(('-only-testing:', '-skip-testing:'))],
                             ['-only-testing:OpenlistiOSUITests/' + expected])
            self.assertIn('-destination id=caller', call)
            self.assertFalse(any('simctl ' in c and 'list runtimes' not in c for c in self.calls))

    def test_ci_only_omits_the_hosted_bundle_when_unused(self):
        result = self.run_fixture('1/3', mode='empty')
        self.assertFalse(self.generated.exists())
        self.assertIn('-only-testing:OpenlistiOSTests', self.launches[0])
        self.assertIn('OpenlistiOSTests ran no tests', result.stderr)
        result = self.run_fixture('2/3', mode='empty')
        self.assertIn('OpenlistiOSUITests ran no tests', result.stderr)
        scheme = self.generated.read_text()
        self.assertIn('BlueprintName="OpenlistiOSUITests"', scheme)
        self.assertNotIn('BlueprintName="OpenlistiOSTests"', scheme)
        self.assertIn('OpenlistReviewSession', scheme)

    def test_lost_destination_reuses_one_build_and_replaces_device_at_most_once(self):
        for mode, count in [('missing', 2), ('boot', 1), ('started', 1)]:
            with self.subTest(mode=mode):
                self.run_fixture('ipad', mode=mode)
                self.assertIn('generic/platform=iOS Simulator', self.build)
                self.assertLess(self.calls.index(self.build), self.calls.index('simctl bootstatus device-1 -b'))
                self.assertEqual(len(self.launches), count)
                self.assertIn('id=device-1' if mode == 'started' else 'id=device-2', self.launches[-1])
                self.assertEqual([c for c in self.calls if c.startswith('simctl delete')],
                                 ['simctl delete device-1'] + ([] if mode == 'started' else ['simctl delete device-2']))

    def test_restoration_is_still_first_and_separate(self):
        result = self.run_fixture('3/3', mode='empty')
        isolated, rest = self.launches
        self.assertIn('-only-testing:OpenlistiOSUITests/' + IPHONE, isolated)
        self.assertIn('-skip-testing:OpenlistiOSUITests/' + IPHONE, rest)
        self.assertIn('the isolated scene restoration test must pass', result.stderr)

    def test_failed_result_produces_a_runnable_selector(self):
        test = {'nodeType': 'Test Case', 'result': 'Failed', 'nodeIdentifier': IPAD + '()'}
        passed = dict(test, nodeIdentifier='Another/test()', result='Passed')
        ui = {'name': 'OpenlistiOSUITests', 'children': [{'children': [test, passed]}]}
        unit = {'name': 'OpenlistiOSTests', 'children': [dict(test, nodeIdentifier='Unit/test()')]}
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'tests.json'
            path.write_text(json.dumps({'testNodes': [{'children': [unit, ui]}]}))
            result = focus('--failed', path)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.split('ios_test=')[-1].strip(), IPAD)
        self.assertEqual(len(result.stdout.splitlines()), 1)


if __name__ == '__main__':
    unittest.main()
