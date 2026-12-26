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

    def fake_xcode(self):
        # Exercise the runner and its result checks without an Apple SDK.
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        (root / 'Tools').mkdir()
        for name in ('run-ios-checks.sh', 'ios-test-focus.py', 'local-build.sh'):
            shutil.copy(TOOLS / name, root / 'Tools')
        (root / 'OpenlistiOSUITests').symlink_to(TOOLS.parent / 'OpenlistiOSUITests')
        (root / 'xcrun').write_text('''#!/bin/bash
case "$1" in
    simctl)
        echo "$*" >> devices
        case "$2" in
            list) echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
            create) echo "device-$(grep -c '^simctl create ' devices)" ;;
        esac ;;
    xcresulttool)
        if [[ "$*" == *Restoration.xcresult* ]]; then cat scene.json; else cat results.json; fi ;;
    *) exit 1 ;;
esac
''')
        (root / 'xcodebuild').write_text('''#!/bin/bash
if [[ "$1" == -xctestrun ]]; then
    echo "$*" >> invocation
    if [[ -f launch-error && ( "$*" != *id=device-2* || -f fail-again ) ]]; then
        cat launch-error
        mkdir -p build/ios/Tests.xcresult
        exit 70
    fi
    exit 0
fi
echo "$*" > build-args
mkdir -p build/ios/DerivedData/Build/Products
touch build/ios/DerivedData/Build/Products/test.xctestrun
''')
        for name in ('xcrun', 'xcodebuild'):
            (root / name).chmod(0o755)
        (root / 'Tools/verify-ios-build.py').write_text(
            'import sys\nfrom pathlib import Path\nPath("verified").write_text(sys.argv[1])\n')
        return root

    def results(self, root, ui_test, *, unit=False, ui_result='Passed'):
        def bundle(name, test, result='Passed'):
            return dict(nodeType='UI test bundle' if 'UI' in name else 'Unit test bundle', name=name, children=[
                dict(nodeType='Test Case', nodeIdentifier=test, result=result)])
        bundles = [bundle('OpenlistiOSUITests', ui_test, ui_result)]
        if unit:
            bundles.append(bundle('OpenlistiOSTests', 'Unit/testExample'))
        (root / 'results.json').write_text(json.dumps({'testNodes': [dict(children=bundles)]}))

    def run_checks(self, root, *args, device='fake', **settings):
        # Use the fake runtime even if the caller has selected a different one.
        env = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='workflow_dispatch',
                   OPENLIST_IOS_UDID=device, PATH=f'{root}:' + os.environ['PATH'], **settings)
        return subprocess.run(['bash', 'Tools/run-ios-checks.sh', *args], cwd=root, env=env,
                              capture_output=True, text=True)

    def test_runner_passes_only_the_requested_selector_to_xcode(self):
        root = self.fake_xcode()
        for part, selector, expected in [('ipad', '', 'IPadShellUITests'), ('ipad', IPAD, IPAD),
                                         ('1/3', IPHONE, IPHONE)]:
            self.results(root, selector or IPAD)
            result = self.run_checks(root, OPENLIST_IOS_TEST=selector, OPENLIST_IOS_PART=part)
            self.assertEqual(result.returncode, 0, result.stderr)
            build = (root / 'build-args').read_text().split()
            self.assertIn('CODE_SIGNING_ALLOWED=NO', build)
            self.assertIn('ICLOUD_CONTAINER_ENVIRONMENT=', build)
            (root / 'build-args').unlink()
            call = (root / 'invocation').read_text().split()
            self.assertEqual([arg for arg in call if arg.startswith(('-only-testing:', '-skip-testing:'))],
                             ['-only-testing:OpenlistiOSUITests/' + expected])
            (root / 'invocation').unlink()

    def test_replace_a_lost_simulator_only_before_testing(self):
        lost = 'The test runner hung before establishing connection.'
        # This process log precedes the first XCTest suite, sometimes by minutes.
        stalled = ('[Default] Running tests...\nThe test runner crashed while preparing to run tests: '
                   'OpenlistiOSUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]')
        for log, device, persistent, launches, passes in [
                (lost, '', False, 2, True), (stalled, '', False, 2, True),
                (lost, '', True, 2, False), (lost, 'mine', False, 1, False),
                ('Test Suite MyTests started\n' + lost, '', False, 1, False),
                ('◇ Test run started.\n' + stalled, '', False, 1, False),
                ('The test runner crashed while preparing to run tests: app init', '', False, 1, False)]:
            with self.subTest(log=log, device=device, persistent=persistent):
                root = self.fake_xcode()
                self.results(root, IPAD)
                (root / 'launch-error').write_text(log + '\n')
                if persistent:
                    (root / 'fail-again').touch()
                result = self.run_checks(root, device=device, OPENLIST_IOS_PART='ipad')
                self.assertEqual(result.returncode == 0, passes, result.stdout + result.stderr)
                calls = (root / 'invocation').read_text().splitlines()
                self.assertEqual(len(calls), launches)
                simctl = (root / 'devices').read_text().splitlines()
                self.assertEqual([line for line in simctl if line.startswith('simctl delete ')],
                                 [] if device else [f'simctl delete device-{n+1}' for n in range(launches)])
                if launches == 2:
                    self.assertIn('id=device-1', calls[0])
                    self.assertEqual(calls[0].replace('id=device-1', 'id=device-2'), calls[1])
                    self.assertTrue((root / 'build/ios/Startup.xcresult').is_dir())

    def test_one_verified_build_can_feed_multiple_devices(self):
        root = self.fake_xcode()
        output = root / 'outputs'
        affected = '20261216.0451.1'
        for image, requested, focus_test, decision in [
            (affected, '', '', 'no'), (affected, 'true', '', 'yes'),
            (affected, '', IPAD, 'yes'), ('20261217.0000.1', '', '', 'yes'),
        ]:
            with self.subTest(image=image, requested=requested, focus=focus_test):
                output.write_text('')
                result = self.run_checks(root, '--build-for-testing', ImageVersion=image,
                                         OPENLIST_TRY_SIMULATORS=requested, OPENLIST_IOS_TEST=focus_test,
                                         GITHUB_OUTPUT=str(output))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(output.read_text().strip(), 'simulator=' + decision)
                self.assertIn('generic/platform=iOS Simulator', (root / 'build-args').read_text())
                self.assertTrue((root / 'verified').read_text().endswith('/OpenlistiOS.app'))
                (root / 'verified').unlink()
                (root / 'build-args').unlink()
        self.assertFalse((root / 'invocation').exists())
        for part in ('1/3', 'ipad'):
            self.results(root, IPAD if part == 'ipad' else IPHONE, unit=part == '1/3')
            result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART=part)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('test.xctestrun', (root / 'invocation').read_text())
            self.assertFalse((root / 'build-args').exists())
            (root / 'invocation').unlink()
        # The iPad's UI-only results cannot stand in for the phone's unit tests.
        result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART='1/3')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('OpenlistiOSTests ran no tests', result.stderr)

        # A retry in the separate restoration invocation used to disappear
        # from a green job's summary.
        scene = dict(nodeType='Test Case', name=IPHONE.split('/')[1], nodeIdentifier=IPHONE,
                     children=[dict(nodeType='Repetition', result=s) for s in ('Failed', 'Passed')])
        (root / 'scene.json').write_text(json.dumps({'testNodes': [scene]}))
        self.results(root, 'WidgetsUITests/testFocusLiveActivity')
        result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART='3/3')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Passed only on its second run: ' + IPHONE, result.stdout)
        self.assertIn('2 iOS tests completed', result.stdout)

        self.results(root, 'WidgetsUITests/testSayTasksControl()', ui_result='Expected Failure')
        result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART='3/3')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('1 expected failure.', result.stdout)
        self.results(root, 'WidgetsUITests/testWidgetGallery()', ui_result='Expected Failure')
        result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART='3/3')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('OpenlistiOSUITests ran no tests or did not pass', result.stderr)

        (root / 'build/ios/DerivedData/Build/Products/test.xctestrun').unlink()
        result = self.run_checks(root, '--test-without-building')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('No .xctestrun', result.stderr)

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
