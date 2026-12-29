"""Focused dispatch must select a real test, never shrink normal CI coverage. On your own Mac a list must run in full,
and never pass for a full run."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
SCHEME = Path('openlist.xcodeproj/xcshareddata/xcschemes/OpenlistiOS.xcscheme')
IPAD = 'IPadShellUITests/testDraggingARowOntoTodayAndACalendarDay'
IPHONE = 'NavigationUITests/testThePlaceComesBackAfterTheSystemEndsTheApp'
LAUNCH, PAGE, TABS, HISTORY = ('LaunchTests/testLaunchesIntoToday', 'ShellUITests/testListPageAndTaskDetail',
                               'ShellUITests/testTabsCaptureAndSettings', 'NavigationUITests/testTaskHistoryIsAPage')
# What the stand-ins below have built, and how each test ends.
BUILT = {'OpenlistiOSTests/DayTests/adds': 'Passed', 'OpenlistiOSTests/DayTests/reads': 'Passed',
         **{f'OpenlistiOSUITests/{test}': 'Passed' for test in (IPAD, LAUNCH, HISTORY, IPHONE, PAGE, TABS)}}
XCRUN = '''#!/bin/bash
case "$2" in
    list) echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
    create) echo "${4##*.}" >> calls; echo phone ;;
    uninstall) echo uninstall >> calls ;;
    get) cat "$6/results.json" ;;
esac
'''
XCODEBUILD = '''#!/usr/bin/env python3
import json, sys
from pathlib import Path

def note(*words):
    with open('calls', 'a') as calls:
        print(*words, file=calls)

arguments = sys.argv[1:]
if arguments[0] != '-xctestrun':
    note('build')
    products = Path('build/ios/DerivedData/Build/Products')
    products.mkdir(parents=True)
    (products / 'test.xctestrun').touch()
    sys.exit()

only, skip = ({argument.split(':')[1] + '/' for argument in arguments if argument.startswith(kind)} for kind in ('-only-testing', '-skip-testing'))
if only & skip:
    sys.exit('Its manual does not say what it does with a test that is in both')
ran, bundles = [], {}
for test, result in json.loads(Path('built').read_text()).items():
    if (test + '/').startswith(tuple(only or ['Openlist'])) and not (test + '/').startswith(tuple(skip)):
        bundle, name = test.split('/', 1)
        ran.append(name)
        bundles.setdefault(bundle, []).append(dict(nodeType='Test Case', name=name.split('/')[1] + '()', nodeIdentifier=name + '()', result=result))
folder = Path(arguments[arguments.index('-resultBundlePath') + 1])
folder.mkdir()
(folder / 'results.json').write_text(json.dumps({'testNodes': [{'children': [
    dict(nodeType='UI test bundle', name=name, children=cases) for name, cases in bundles.items()]}]}))
note(folder.stem, *ran)
sys.exit(65 if 'Failed' in str(bundles) else 0)
'''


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
        for name in ('run-ios-checks.sh', 'ios-test-focus.py', 'local-build.sh', 'ios-simulator.sh', 'ios-test-run.py'):
            shutil.copy(TOOLS / name, root / 'Tools')
        (root / 'OpenlistiOSUITests').symlink_to(TOOLS.parent / 'OpenlistiOSUITests')
        (root / SCHEME).parent.mkdir(parents=True)
        shutil.copy(TOOLS.parent / SCHEME, root / SCHEME)
        (root / 'xcrun').write_text('''#!/bin/bash
case "$1" in
    simctl)
        echo "$*" >> devices
        case "$2" in
            list) echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
            create)
                device="device-$(grep -c '^simctl create ' devices)"
                if [[ -f "create-$device" ]]; then exit 124; fi
                echo "$device" ;;
            bootstatus) if [[ -f "boot-$3" ]]; then exit 124; fi ;;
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
echo "$*" >> build-args
if [[ "$4" != OpenlistiOS ]]; then
    cp openlist.xcodeproj/xcuserdata/*/xcschemes/"$4.xcscheme" generated.xcscheme || exit 1
fi
if [[ -f fail-build ]]; then exit 65; fi
mkdir -p build/ios/DerivedData/Build/Products
touch build/ios/DerivedData/Build/Products/test.xctestrun
''')
        # Xcode runners can lack GNU timeout.
        (root / 'timeout').write_text('#!/bin/sh\nexit 127\n')
        for name in ('xcrun', 'xcodebuild', 'timeout'):
            (root / name).chmod(0o755)
        (root / 'Tools/verify-ios-build.py').write_text(
            'import sys\nfrom pathlib import Path\nPath("verified").write_text(sys.argv[1])\n')
        return root

    def results(self, root, *ui_tests, unit=False, ui_result='Passed'):
        def bundle(name, *tests, result='Passed'):
            return dict(nodeType='UI test bundle' if 'UI' in name else 'Unit test bundle', name=name, children=[
                dict(nodeType='Test Case', nodeIdentifier=test, result=result) for test in tests])
        bundles = [bundle('OpenlistiOSUITests', *ui_tests, result=ui_result)]
        if unit:
            bundles.append(bundle('OpenlistiOSTests', 'Unit/testExample'))
        (root / 'results.json').write_text(json.dumps({'testNodes': [dict(children=bundles)]}))

    def run_checks(self, root, *args, device='fake', **settings):
        # Use the fake runtime even if the caller has selected a different one.
        env = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='workflow_dispatch',
                   OPENLIST_IOS_UDID=device, PATH=f'{root}:' + os.environ['PATH'], **settings)
        return subprocess.run(['bash', 'Tools/run-ios-checks.sh', *args], cwd=root, env=env,
                              capture_output=True, text=True, timeout=60)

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
            self.assertEqual(set((root / 'devices').read_text().splitlines()), {'simctl list runtimes'})
            (root / 'invocation').unlink()
        # The last one again, with the unit tests or another UI test in its results too.
        for ui_tests, unit in [([IPHONE], True), ([IPHONE, HISTORY], False)]:
            self.results(root, *ui_tests, unit=unit)
            result = self.run_checks(root, OPENLIST_IOS_TEST=IPHONE)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(f'expected only {IPHONE} in the diagnostic result', result.stderr)

    def test_only_independent_ui_builds_omit_the_hosted_unit_bundle(self):
        for part, selector, ui_only, fail in [
                ('', '', False, False), ('1/3', '', False, False), ('2/3', '', True, False),
                ('3/3', '', True, False), ('ipad', '', True, False), ('1/3', IPHONE, True, False),
                ('ipad', '', True, True)]:
            with self.subTest(part=part, selector=selector, fail=fail):
                root = self.fake_xcode()
                if fail:
                    (root / 'fail-build').touch()
                result = self.run_checks(root, '--build-for-testing', OPENLIST_IOS_PART=part, OPENLIST_IOS_TEST=selector)
                self.assertEqual(result.returncode == 0, not fail, result.stderr + result.stdout)
                self.assertEqual((root / SCHEME).read_bytes(), (TOOLS.parent / SCHEME).read_bytes())
                self.assertEqual(list((root / 'openlist.xcodeproj/xcuserdata').rglob('*.xcscheme')), [])
                generated = root / 'generated.xcscheme'
                self.assertEqual(generated.exists(), ui_only)
                if ui_only:
                    scheme = generated.read_text()
                    self.assertIn('BlueprintName="OpenlistiOSUITests"', scheme)
                    self.assertNotIn('BlueprintName="OpenlistiOSTests"', scheme)
                    self.assertIn('OpenlistReviewSession', scheme)
                if part == 'ipad' and not fail:
                    self.results(root, IPAD)
                    result = self.run_checks(root, '--test-without-building', OPENLIST_IOS_PART=part)
                    self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                    self.assertEqual(len((root / 'build-args').read_text().splitlines()), 1)

    def test_create_boot_and_launch_share_one_replacement(self):
        for faults, passes, builds, launches, deleted in [
                (['create-device-1'], True, 1, 1, [2]),
                (['boot-device-1'], True, 1, 1, [1, 2]),
                (['create-device-1', 'create-device-2'], False, 0, 0, []),
                (['create-device-1', 'boot-device-2'], False, 1, 0, [2]),
                (['boot-device-1', 'boot-device-2'], False, 1, 0, [1, 2]),
                (['boot-device-1', 'launch-error'], False, 1, 1, [1, 2]),
                (['launch-error', 'boot-device-2'], False, 1, 1, [1, 2])]:
            with self.subTest(faults=faults):
                root = self.fake_xcode()
                self.results(root, IPAD)
                for fault in faults:
                    (root / fault).touch()
                if 'launch-error' in faults:
                    (root / 'launch-error').write_text('xcodebuild: error: Unable to find a destination matching\n')
                    (root / 'fail-again').touch()
                result = self.run_checks(root, device='', OPENLIST_IOS_PART='ipad')
                self.assertEqual(result.returncode == 0, passes, result.stderr + result.stdout)
                devices = (root / 'devices').read_text().splitlines()
                self.assertEqual(sum(call.startswith('simctl create ') for call in devices), 2)
                self.assertEqual([call for call in devices if call.startswith('simctl delete ')],
                                 [f'simctl delete device-{i}' for i in deleted])
                for name, count in [('build-args', builds), ('invocation', launches)]:
                    path = root / name
                    self.assertEqual(len(path.read_text().splitlines()) if path.exists() else 0, count)
                if passes:
                    self.assertIn('id=device-2', (root / 'invocation').read_text())

    def test_replace_a_lost_simulator_only_before_testing(self):
        lost = 'The test runner hung before establishing connection.'
        # This process log precedes the first XCTest suite, sometimes by minutes.
        stalled = ('[Default] Running tests...\nThe test runner crashed while preparing to run tests: '
                   'OpenlistiOSUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]')
        for log, device, persistent, launches, passes in [
                (lost, '', False, 2, True), (stalled, '', False, 2, True),
                ('xcodebuild: error: Unable to find a destination matching', '', False, 2, True),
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
                self.assertEqual(len((root / 'build-args').read_text().splitlines()), 1)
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
        passed = dict(test, nodeIdentifier='Another/test()', result='Passed', children=[
            dict(nodeType='Repetition', result=result) for result in ('Failed', 'Passed')])
        expected = dict(test, nodeIdentifier='WidgetsUITests/testSayTasksControl()', result='Expected Failure')
        ui = {'name': 'OpenlistiOSUITests', 'children': [{'children': [test, passed, expected]}]}
        unit = {'name': 'OpenlistiOSTests', 'children': [dict(test, nodeIdentifier='Unit/test()')]}
        # Xcode adds this when none of the tests it was asked for is in the build.
        gone = {'name': 'Missing Items', 'children': [dict(test, result='Skipped')]}
        for github, printed in [('true', f'Rerun this UI test with workflow_dispatch input ios_test={IPAD}\n'),
                                ('', f'To repeat only what failed: OPENLIST_IOS_TEST="unit {IPAD}" ./Tools/run-ios-checks.sh\n')]:
            with tempfile.TemporaryDirectory() as temp, mock.patch.dict(os.environ, GITHUB_ACTIONS=github):
                path = Path(temp) / 'tests.json'
                path.write_text(json.dumps({'testNodes': [{'children': [unit, ui, gone]}]}))
                result = focus('--failed', path)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, printed)

    def run_lists(self, *runs):
        """Has run-ios-checks.sh do these at once, as on your own Mac: the names, how the tests end that don't just pass
        (with None, one isn't in the build) and more settings. For each, what it printed, whether it passed and what it did."""
        processes = []
        for names, ends, settings in runs:
            root = self.fake_xcode()
            built = {test: result for test, result in {**BUILT, **ends}.items() if result}
            for name, text in {'xcrun': XCRUN, 'xcodebuild': XCODEBUILD, 'built': json.dumps(built), 'calls': '',
                               'Tools/ios-simulator.sh': 'take_simulator_turn() { :; }\n'}.items():
                (root / name).write_text(text)
            env = {name: value for name, value in os.environ.items() if not name.startswith(('OPENLIST_', 'GITHUB_'))}
            env.update(OPENLIST_IOS_TEST=names, PATH=f'{root}:' + os.environ['PATH'], **settings)
            processes.append((root, subprocess.Popen(['/bin/bash', 'Tools/run-ios-checks.sh'], cwd=root, env=env, text=True,
                                                     stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)))
        return [(process.communicate()[0].splitlines(), process.returncode == 0, (root / 'calls').read_text().splitlines())
                for root, process in processes]

    def test_a_list_runs_in_the_order_of_a_full_run(self):
        units, place = 'Units DayTests/adds DayTests/reads', f'Restoration {IPHONE}'
        table = [
            ('unit', 2, ['Tests DayTests/adds DayTests/reads']),
            (f'{TABS} LaunchTests', 2, [f'Tests {LAUNCH} {TABS}']),
            (f'ShellUITests {TABS}', 2, [f'Tests {PAGE} {TABS}']),
            (f'{TABS} unit', 3, [units, 'uninstall', f'Tests {TABS}']),
            ('unit LaunchTests unit', 3, [units, 'uninstall', f'Tests {LAUNCH}']),
            # The restoration test goes first only if there are others to run after it.
            (IPHONE, 1, [f'Tests {IPHONE}']),
            (f'unit {IPHONE}', 3, [units, 'uninstall', f'Tests {IPHONE}']),
            (f'{TABS} {IPHONE}', 2, [place, f'Tests {TABS}']),
            ('NavigationUITests', 2, [place, f'Tests {HISTORY}']),
            ('LaunchTests NavigationUITests unit', 5, [units, 'uninstall', place, f'Tests {LAUNCH} {HISTORY}']),
            ('IPadShellUITests', 1, [f'Tests {IPAD}']),
            (f'unit {IPAD}', 3, [units, 'uninstall', f'Tests {IPAD}']),
        ]
        # The names decide on the device, whatever part is set.
        runs = self.run_lists(*[(names, {}, dict(OPENLIST_IOS_PART='1/3' if 'IPad' in names else 'ipad')) for names, _, _ in table])
        for (names, count, steps), (printed, passed, calls) in zip(table, runs):
            with self.subTest(names):
                self.assertTrue(passed, printed)
                self.assertEqual(calls, ['iPad-Pro-11-inch-M5-12GB' if 'IPad' in names else 'iPhone-18-Pro', 'build', *steps])
                self.assertEqual(printed[-1], f'Partial run: only these tests ran ({count}): {names}')

    def test_a_wrong_list_is_refused_before_anything_is_built(self):
        table = {f'IPadShellUITests {iphone}': f'iPad and iPhone tests need a run each: one for IPadShellUITests, another for {iphone}.'
                 for iphone in ('LaunchTests', f'{LAUNCH} unit')}
        for names, wrong in [('unit ShellUITest LaunchTests/testLaunch', 'ShellUITest LaunchTests/testLaunch'),
                             ('CaptureGalleryUITests MotionFramesUITests/testMicrophoneOffRises', None), ('unit,LaunchTests', None),
                             ('unit/adds', None), ('../LaunchTests', None), ('LaunchTests/', None), ('Support', None), (' ', 'none named')]:
            table[names] = (f'Unknown or capture-only UI tests: {wrong or names}. OPENLIST_IOS_TEST takes UI test classes, '
                            'ClassName/testMethodName and unit, for the unit tests, with spaces between them. The file of a '
                            'capture-only class says how to run it.')
        github = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='workflow_dispatch')
        single = {names: f'Unknown or capture-only UI test: {names}. Specify one as ClassName/testMethodName'
                  for names in ('unit', 'LaunchTests', f'{LAUNCH} {TABS}')}
        runs = self.run_lists(*[(names, {}, {}) for names in table], *[(names, {}, github) for names in single])
        for (names, message), (printed, passed, calls) in zip([*table.items(), *single.items()], runs):
            with self.subTest(names):
                self.assertEqual((printed, passed, calls), ([message], False, []))

    def test_every_name_needs_a_test_and_every_test_has_to_pass(self):
        unit, ui = 'OpenlistiOSTests/DayTests/', 'OpenlistiOSUITests/'
        missing = 'iOS checks failed: no test ran for {0}. To build again and run only that: OPENLIST_IOS_TEST="{0}" ./Tools/run-ios-checks.sh'
        repeat = 'To repeat only what failed: OPENLIST_IOS_TEST="{}" ./Tools/run-ios-checks.sh'
        table = [
            (f'unit LaunchTests {TABS} {PAGE}', {ui + LAUNCH: None, ui + TABS: None}, [missing.format(f'LaunchTests {TABS}')]),
            ('unit LaunchTests', {unit + 'adds': None, unit + 'reads': None}, [missing.format('unit')]),
            # The restoration test alone doesn't stand for the rest of its class.
            ('NavigationUITests', {ui + HISTORY: None}, [missing.format('NavigationUITests')]),
            ('LaunchTests NavigationUITests', {ui + HISTORY: None}, [missing.format('NavigationUITests')]),
            ('unit ShellUITests', {ui + PAGE: 'Skipped'},
             ['iOS checks failed: OpenlistiOSUITests ran no tests or did not pass', repeat.format(PAGE)]),
            ('NavigationUITests', {ui + IPHONE: 'Skipped'},
             ['iOS checks failed: the isolated scene restoration test must pass', repeat.format(IPHONE)]),
            ('unit LaunchTests', {unit + 'adds': 'Skipped'},
             ['iOS checks failed: OpenlistiOSTests ran no tests or did not pass', repeat.format('unit')]),
        ]
        for (names, ends, last), (printed, passed, _) in zip(table, self.run_lists(*[(names, ends, {}) for names, ends, _ in table])):
            with self.subTest(names, ends=ends):
                self.assertFalse(passed)
                self.assertEqual(printed[-len(last):], last)

    def test_a_failed_run_says_how_to_repeat_only_what_failed(self):
        def fail(*tests):
            return {test: 'Failed' for test in BUILT if test.endswith(tests)}

        table = [
            ('unit LaunchTests', fail('/adds', LAUNCH), {}, 'unit'),
            (f'LaunchTests {PAGE} {TABS}', fail(LAUNCH, TABS), {}, f'{LAUNCH} {TABS}'),
            ('NavigationUITests', fail(IPHONE), {}, IPHONE),
            ('', fail('/adds', '/reads', LAUNCH), {}, 'unit'),
            ('', fail(LAUNCH, TABS), {}, f'{LAUNCH} {TABS}'),
            ('', fail('/adds', LAUNCH), dict(OPENLIST_IOS_PART='1/3'), f'unit {LAUNCH}'),
        ]
        for (names, _, settings, failed), (printed, passed, _) in zip(table, self.run_lists(*[row[:3] for row in table])):
            with self.subTest(names, settings=settings, failed=failed):
                self.assertFalse(passed)
                self.assertEqual(printed[-1], f'To repeat only what failed: OPENLIST_IOS_TEST="{failed}" ./Tools/run-ios-checks.sh')
        github = dict(GITHUB_ACTIONS='true', OPENLIST_IOS_PART='1/3')
        (full, passed, _), (failed, _, _) = self.run_lists(('', {}, {}), ('', fail('/adds', LAUNCH), github))
        self.assertTrue(passed, full)
        self.assertEqual(full[-1], '7 iOS tests completed. 0 passed on retry, 0 expected failures.')
        self.assertEqual(failed[-1], f'Rerun this UI test with workflow_dispatch input ios_test={LAUNCH}')
        self.assertNotIn('To repeat only what failed', ' '.join(failed))
