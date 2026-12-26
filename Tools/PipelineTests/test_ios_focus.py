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

    def test_runner_passes_only_the_requested_selector_to_xcode(self):
        # Stop at test launch, before any real Xcode invocation or simulator boot.
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / 'Tools').mkdir()
            for name in ('run-ios-checks.sh', 'ios-test-focus.py'):
                shutil.copy(TOOLS / name, root / 'Tools')
            (root / 'OpenlistiOSUITests').symlink_to(TOOLS.parent / 'OpenlistiOSUITests')
            (root / 'xcrun').write_text('''#!/bin/bash
[[ "$1" == simctl ]] || exit 1
echo com.apple.CoreSimulator.SimRuntime.iOS-27-0
''')
            (root / 'xcodebuild').write_text('''#!/bin/bash
if [[ "$1" == -xctestrun ]]; then
    echo "$*" > invocation
    exit 1
fi
echo "$*" > build-args
mkdir -p build/ios/DerivedData/Build/Products
touch build/ios/DerivedData/Build/Products/test.xctestrun
''')
            for name in ('xcrun', 'xcodebuild'):
                (root / name).chmod(0o755)
            for part, selector, expected in [('ipad', '', 'IPadShellUITests'), ('ipad', IPAD, IPAD),
                                             ('1/3', IPHONE, IPHONE)]:
                # The fake simulator has its own runtime, independent of the caller's Xcode settings.
                env = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='workflow_dispatch',
                           OPENLIST_IOS_TEST=selector, OPENLIST_IOS_PART=part, OPENLIST_IOS_UDID='fake',
                           PATH=f'{root}:' + os.environ['PATH'])
                result = subprocess.run(['bash', 'Tools/run-ios-checks.sh'], cwd=root, env=env,
                                        capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue((root / 'invocation').is_file(), result.stderr)
                build = (root / 'build-args').read_text().split()
                self.assertIn('CODE_SIGNING_ALLOWED=NO', build)
                self.assertIn('ICLOUD_CONTAINER_ENVIRONMENT=', build)
                (root / 'build-args').unlink()
                call = (root / 'invocation').read_text().split()
                self.assertEqual([arg for arg in call if arg.startswith(('-only-testing:', '-skip-testing:'))],
                                 ['-only-testing:OpenlistiOSUITests/' + expected])
                (root / 'invocation').unlink()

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
