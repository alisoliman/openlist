"""An iOS run that gets nowhere ends by itself, is never repeated once a test has started, and names the tests that hung.

Stand-ins replace Xcode and the clock, which moves only when a stand-in says so. Each test starts its runs together."""
import json
import os
import re
import runpy
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
RESTORATION = 'OpenlistiOSUITests/NavigationUITests/testThePlaceComesBackAfterTheSystemEndsTheApp'
STARTED = "Test Case '-[OpenlistiOSUITests.A testB]' started (Iteration 1 of 2).\n"
# XCTest's words for a test that takes too long, and Swift Testing's.
LATE = ("Test Case '-[OpenlistiOSUITests.A testB]' exceeded execution time allowance of 10 minutes. The test may have hung.",
        '✘ Test example() recorded an issue at UnitTests.swift:1:2: Time limit was exceeded: 600.000 seconds')
SHELL = f'''
clock() {{ until [[ -e begun ]]; do sleep 0.05; done; echo "$1" > later; mv later clock; }}
hold() {{ for ((i = 0; i < 300; i++)); do sleep 0.2; done; }}  # Until something stops it.
say() {{ echo "$1"; until grep -qxF -- "$1" log; do sleep 0.1; done; }}  # And see it passed on.
start() {{ say "{STARTED.strip()}"; }}
'''
XCRUN = '''#!/bin/bash
case "$*" in
    "simctl list runtimes") echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
    "simctl create"*) echo create >> calls; echo "phone-$(grep -c create calls)" ;;
    "simctl "*) echo "${*:2}" >> calls ;;
    "xcresulttool get"*) name=${6##*/}; cat "${name%.xcresult}.json" ;;
esac
'''
# Each run of the tests does what the next word of the plan says, and passes without one.
#   124     ends as ios-test-run.py does after a run without a test
#   lost    loses the simulator before a test
#   fails   starts a test, which fails
#   late    has a UI test and a unit test that take too long, and prints a lot more
#   waits   starts no test, and prints a lot more once it is stopped
#   hangs   does the same, and the time limit passes
XCODEBUILD = f'''#!/bin/bash
{SHELL}
[[ "$*" =~ id=([^ ]+).*/([A-Za-z]+)\\.xcresult ]]
echo "${{BASH_REMATCH[2]}} ${{BASH_REMATCH[1]}}" $(printf '%s\\n' "$@" | grep -E '^-(only|skip)-testing:') >> calls
mkdir "build/ios/${{BASH_REMATCH[2]}}.xcresult" || exit 64
read -r word rest < plan
echo "$rest" > plan
case "$word" in
    124) echo "Unable to connect to the simulator."; exit 124 ;;
    lost) echo "The test runner hung before establishing connection."; exit 70 ;;
    late) echo "{STARTED.strip()}"; echo "{LATE[0]}"; echo "{LATE[1]}"; seq 200; exit 65 ;;
    waits|hangs)
        trap 'sleep 1; seq 20000; echo "xcodebuild ends" >> calls; exit 75' INT
        echo "xcodebuild waits" >> calls
        [[ "$word" == waits ]] || clock $(($(<clock) + 1201))
        hold ;;
esac
echo "{STARTED.strip()}"
if [[ "$word" == fails ]]; then exit 65; fi
'''


def case(name):
    return dict(nodeType='Test Case', name=name.split('/')[1], nodeIdentifier=name, result='Passed')


def results(units=(), ui=()):
    return {'testNodes': [dict(children=[dict(nodeType=f'{kind} test bundle', name=name, children=list(cases)) for kind, name, cases in [
        ('Unit', 'OpenlistiOSTests', units), ('UI', 'OpenlistiOSUITests', ui)] if cases])]}


UNIT, PLACE, SCREEN = 'UnitTests/example()', RESTORATION.split('/', 1)[1] + '()', 'ScreensUITests/testExample()'
FULL_RUN = {'Units': results([case(UNIT)]), 'Restoration': results(ui=[case(PLACE)]), 'Tests': results(ui=[case(SCREEN)])}


class IOSRunTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def folder(self, change=('', '')):
        """A new folder with the clock and an ios-test-run.py that goes by it, changed in one place."""
        folder = Path(tempfile.mkdtemp(dir=self.root))
        (folder / 'clock').write_text('0')
        (folder / 'Tools').mkdir()
        text = (TOOLS / 'ios-test-run.py').read_text()
        # It shows that it has begun to look at the clock. Without that a stand-in could set the clock before the run's start.
        clock = ('import time\n', "import time\nif os.path.exists('begun'): os.remove('begun')\n"
                 "time.monotonic = lambda: (float(open('clock').read()), open('begun', 'w'))[0]\n")
        for old, new in clock, change:
            self.assertIn(old, text)
            text = text.replace(old, new, 1)
        (folder / 'Tools/ios-test-run.py').write_text(text)
        return folder

    def start(self, folder, *command, **env):
        # Without the settings of whoever runs these tests. GitHub's runs don't take turns.
        clean = {name: value for name, value in os.environ.items() if not name.startswith(('OPENLIST_', 'GITHUB_'))}
        clean.update(GITHUB_ACTIONS='true', PATH=f'{folder}:{os.environ["PATH"]}', **env)
        with (folder / 'log').open('w') as log:
            process = subprocess.Popen(command, cwd=folder, env=clean, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                                       start_new_session=True)
        process.folder = folder
        self.addCleanup(process.wait)
        self.addCleanup(lambda: process.poll() is None and os.killpg(process.pid, signal.SIGKILL))
        return process

    def watch(self, commands, change=('', '')):
        """Has ios-test-run.py run these lines of bash instead of xcodebuild."""
        return self.start(self.folder(change), sys.executable, 'Tools/ios-test-run.py', '/bin/bash', '-c', SHELL + commands, 'xcodebuild',
                          '-maximum-test-execution-time-allowance', '600', OPENLIST_IOS_START_LIMIT='900')

    def check(self, plan='', results=FULL_RUN, **env):
        """Starts run-ios-checks.sh in a checkout that is already built."""
        folder = self.folder()
        products = folder / 'build/ios/DerivedData/Build/Products'
        products.mkdir(parents=True)
        (products / 'test.xctestrun').touch()
        # From an earlier full run.
        (folder / 'build/ios/Units.xcresult').mkdir()
        for name in 'run-ios-checks.sh', 'ios-test-focus.py', 'ios-simulator.sh':
            shutil.copy(TOOLS / name, folder / 'Tools')
        for name, text in {'xcrun': XCRUN, 'xcodebuild': XCODEBUILD, 'plan': plan, 'calls': '',
                           **{f'{name}.json': json.dumps(result) for name, result in results.items()}}.items():
            (folder / name).write_text(text)
            (folder / name).chmod(0o755)
        return self.start(folder, '/bin/bash', 'Tools/run-ios-checks.sh', '--test-without-building', **env)

    def finish(self, run):
        status = run.wait(120)  # CI's job for these tests has five minutes.
        return status, (run.folder / 'log').read_text()

    def until(self, run, name, line):
        deadline = time.monotonic() + 300
        while line not in (run.folder / name).read_text().splitlines():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.05)

    def calls(self, run, words=None):
        """What the script did with the simulator and the tests, or only the first words of each."""
        return [' '.join(call.split()[:words]) for call in (run.folder / 'calls').read_text().splitlines()]

    def test_ends_xcodebuild_only_when_it_gets_nowhere(self):
        late = 'No test started in 900 seconds, so xcodebuild was stopped.\n'
        silent = 'Nothing was printed for 1500 seconds, so xcodebuild was stopped.\n'
        # What xcodebuild does, the exit status and all that is printed.
        table = [
            ('trap "say ends; exit 75" INT; clock 899; sleep 1; say waits; clock 901; hold', 124, 'waits\n' + late + 'ends\n'),
            ('trap "clock 960; sleep 1; say busy; clock 962; hold" INT; clock 901; hold', 124, late + 'busy\n'),
            # A test that starts while it ends may have found something.
            ('trap "start; exit 75" INT; clock 901; hold', 75, late + STARTED),
            # What was stopped hasn't passed.
            ('trap \'say "ends at $(<clock)"; exit 0\' INT; start; clock 1499; sleep 1; clock 1501; hold', 1, STARTED + silent + 'ends at 1501\n'),
            ('trap "clock 3000" INT; start; clock 1501; hold', 137, STARTED + silent),
            ('trap "exit 75" INT; say "◇ Test run started."; clock 1501; hold', 75, '◇ Test run started.\n' + silent),
            ('start; for n in 1 2 3; do clock $((n * 1400)); sleep 1; say "goes on $n"; done; exit 65', 65, STARTED + 'goes on 1\ngoes on 2\ngoes on 3\n'),
            ('echo out; echo error >&2; printf "no newline"', 0, 'out\nerror\nno newline'),
            # Something that it started can print its last lines.
            ('{ sleep 1; echo last; } & exit 65', 65, 'last\n'),
        ]
        for (commands, *expected), run in zip(table, [self.watch(commands) for commands, _, _ in table]):
            with self.subTest(commands):
                self.assertEqual(self.finish(run), tuple(expected))

    def test_whoever_stops_it_stops_xcodebuild(self):
        late = 'No test started in 900 seconds, so xcodebuild was stopped.\n'
        table = [(number, *row) for number, name in ((signal.SIGINT, 'INT'), (signal.SIGTERM, 'TERM')) for row in [
            (f'trap "say ends; sleep 1; say ended; exit 75" {name}; say ready; hold', 75, 'ready\nends\nended\n'),
            (f'trap "exit 0" {name}; say ready; hold', 1, 'ready\n'),
            # Stopped again, it still has only a minute from the first time.
            (f'again() {{ trap "clock 61; hold" {name}; clock 59; kill -{name} $PPID; }}; trap again {name}; say ready; hold', 137, 'ready\n'),
            # It is already ending a run without a test, but whoever stops it wants no second try.
            ('again() { trap "exit 75" INT TERM; say ready; }; trap again INT; clock 901; hold', 75, late + 'ready\n'),
        ]]
        runs = [self.watch(commands) for _, commands, _, _ in table]
        for (number, *_), run in zip(table, runs):
            self.until(run, 'log', 'ready')
            os.kill(run.pid, number)
        for (number, commands, *expected), run in zip(table, runs):
            with self.subTest(commands, number=number):
                self.assertEqual(self.finish(run), tuple(expected))

    def test_a_stop_before_xcodebuild_has_started_is_not_forgotten(self):
        start = '    process = subprocess.Popen('
        run = self.watch('hold', change=(start, f'    os.kill(os.getpid(), signal.SIGTERM)\n{start}'))
        self.assertEqual(self.finish(run), (128 + signal.SIGTERM, ''))

    def test_a_program_that_xcodebuild_leaves_behind_does_not_hold_the_run(self):
        run = self.watch('sleep 100 & echo $!; exit 65', change=('GRACE = 60', 'GRACE = 1'))
        status, left = self.finish(run)
        self.assertEqual(status, 65)
        os.kill(int(left), signal.SIGKILL)  # This fails if it has ended.

    def test_how_long_a_first_test_may_take_to_start(self):
        for env, seconds in [({}, 900), ({'GITHUB_ACTIONS': 'true'}, 1200), ({'OPENLIST_IOS_UDID': 'mine'}, 1200),
                             ({'GITHUB_ACTIONS': 'true', 'OPENLIST_IOS_START_LIMIT': '60'}, 60)]:
            with self.subTest(env), mock.patch.dict(os.environ, env, clear=True):
                self.assertEqual(runpy.run_path(str(TOOLS / 'ios-test-run.py'))['START_LIMIT'], seconds)

    def test_every_test_has_ten_minutes(self):
        for script in 'run-ios-checks.sh', 'capture-screens.sh':
            commands = re.findall(r'xcodebuild -xctestrun .*?test-without-building', (TOOLS / script).read_text(), re.S)
            self.assertEqual(len(commands), 1, script)
            self.assertIn(' -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600 ',
                          commands[0], script)

    def test_a_full_run_starts_with_the_unit_tests_and_then_removes_the_app(self):
        ours, callers = self.check(), self.check(OPENLIST_IOS_UDID='mine')
        for run, phone in (ours, 'phone-1'), (callers, 'mine'):
            with self.subTest(phone):
                status, printed = self.finish(run)
                self.assertEqual(status, 0, printed)
                self.assertIn('Running the unit tests first. The UI tests follow only if they pass.\n', printed)
                self.assertIn('3 iOS tests completed. 0 passed on retry', printed)
                calls = self.calls(run)
                last = next(call for call in calls if call.startswith(f'Tests {phone} -skip-testing:'))
                self.assertLessEqual({'-skip-testing:OpenlistiOSTests', f'-skip-testing:{RESTORATION}'}, set(last.split()))
                self.assertNotIn('-only-testing', last)
                expected = ['create', f'bootstatus {phone} -b', f'Units {phone} -only-testing:OpenlistiOSTests',
                            f'uninstall {phone} solimanali.openlist.ios', f'Restoration {phone} -only-testing:{RESTORATION}', last,
                            f'shutdown {phone}', f'delete {phone}']
                # Only the tests run on the caller's simulator.
                self.assertEqual(calls, expected if run is ours else [call for call in expected if '-testing:' in call])

    def test_a_full_run_needs_a_result_from_every_bundle(self):
        messages = {'Units': 'OpenlistiOSTests ran no tests', 'Restoration': 'the isolated scene restoration test must pass',
                    'Tests': 'OpenlistiOSUITests ran no tests'}
        for name, run in [(name, self.check(results={**FULL_RUN, name: results()})) for name in messages]:
            with self.subTest(name):
                status, printed = self.finish(run)
                self.assertNotEqual(status, 0)
                self.assertIn('iOS checks failed: ' + messages[name], printed)

    def test_parts_keep_their_order(self):
        both, screens = results([case(UNIT)], [case(SCREEN)]), {'Tests': results(ui=[case(SCREEN)])}
        parts = {'1/3': ({'Tests': both}, ['Tests phone-1 -only-testing:OpenlistiOSTests -only-testing:OpenlistiOSUITests/ScreensUITests']),
                 '2/3': (screens, ['Tests phone-1 -only-testing:OpenlistiOSUITests/InteractionUITests']),
                 '3/3': (FULL_RUN, [f'Restoration phone-1 -only-testing:{RESTORATION}', 'Tests phone-1 -only-testing:OpenlistiOSUITests -skip']),
                 'ipad': (screens, ['Tests phone-1 -only-testing:OpenlistiOSUITests/IPadShellUITests'])}
        for part, run in [(part, self.check(results=parts[part][0], OPENLIST_IOS_PART=part)) for part in parts]:
            with self.subTest(part):
                status, printed = self.finish(run)
                self.assertEqual(status, 0, printed)
                calls = self.calls(run)[2:-2]
                self.assertEqual([call[:len(start)] for call, start in zip(calls, parts[part][1])], parts[part][1])
                self.assertEqual(len(calls), len(parts[part][1]))

    def test_a_run_without_a_test_gets_one_new_simulator(self):
        steps = ['Units', 'uninstall', 'Restoration', 'Tests']
        plans = {0: '124', 2: 'passes 124', 3: 'passes passes 124'}
        for step, run in [(step, self.check(plan)) for step, plan in plans.items()]:
            with self.subTest(steps[step]):
                status, printed = self.finish(run)
                self.assertEqual(status, 0, printed)
                self.assertIn('3 iOS tests completed.', printed)
                self.assertEqual(self.calls(run, 2), [
                    'create', 'bootstatus phone-1', *(f'{name} phone-1' for name in steps[:step + 1]), 'shutdown phone-1', 'delete phone-1',
                    'create', 'bootstatus phone-2', *(f'{name} phone-2' for name in steps[step:]), 'shutdown phone-2', 'delete phone-2'])
                first, second = (call for call in self.calls(run) if call.startswith(steps[step]))
                self.assertEqual(first.replace('phone-1', 'phone-2'), second)
                self.assertTrue((run.folder / 'build/ios/Startup.xcresult').is_dir())

    def test_what_is_not_tried_again_and_what_is_said(self):
        busy = ('These tests did not run: try again when the Mac is less busy, allow more seconds with OPENLIST_IOS_START_LIMIT, '
                'or check whether the app hangs as it opens.')
        callers = busy + ' It can also help to remove the app from that simulator, or to leave out OPENLIST_IOS_UDID and test on a new one.'
        table = [
            ('hangs hangs', {}, busy + '\n', ['Units phone-1', 'Units phone-2']),
            ('lost 124', {}, busy + '\n', ['Units phone-1', 'Units phone-2']),
            ('passes 124 passes 124', {}, busy + '\n', ['Units phone-1', 'Restoration phone-1', 'Restoration phone-2', 'Tests phone-2']),
            ('124', {'OPENLIST_IOS_UDID': 'mine'}, callers + '\n', ['Units mine']),
            ('fails', {}, 'Test run failed after', ['Units phone-1']),
            ('124 lost', {}, 'Test run failed after', ['Units phone-1', 'Units phone-2']),
            ('passes lost', {}, 'Test run failed after', ['Units phone-1', 'Restoration phone-1']),
        ]
        for (plan, env, message, tests), run in zip(table, [self.check(plan, **env) for plan, env, _, _ in table]):
            with self.subTest(plan=plan, env=env):
                status, printed = self.finish(run)
                self.assertEqual(status, 1, printed)
                # What xcodebuild said last comes with it.
                log = (run.folder / 'build/ios/test.log').read_text()
                self.assertIn('\n'.join([*log.splitlines()[-100:], message]), printed)
                self.assertEqual('did not run' in printed, 'Test run failed' not in printed, printed)
                calls = self.calls(run, 2)
                self.assertEqual([call for call in calls if call.split()[0] in ('Units', 'Restoration', 'Tests')], tests)
                self.assertEqual(calls.count('create'), len([call for call in calls if call.startswith('delete')]))
                for text in printed, log:
                    self.assertEqual(text.count('No test started in 1200 seconds, so xcodebuild was stopped.\n'), plan.count('hangs'))

    def test_ctrl_c_deletes_the_simulator_once_xcodebuild_has_ended(self):
        run = self.check('waits')
        self.until(run, 'calls', 'xcodebuild waits')
        os.killpg(run.pid, signal.SIGINT)
        self.finish(run)
        self.assertEqual(self.calls(run)[-3:], ['xcodebuild ends', 'shutdown phone-1', 'delete phone-1'])

    def test_a_test_that_takes_too_long_is_named_and_fails_the_run(self):
        run = self.check('passes passes late')
        status, printed = self.finish(run)
        self.assertEqual(status, 1, printed)
        self.assertIn('\nA.testB exceeded execution time allowance of 10 minutes. The test may have hung.\n' + LATE[1] + '\n', printed)
        self.assertEqual(self.calls(run, 2)[2:], ['Units phone-1', 'uninstall phone-1', 'Restoration phone-1', 'Tests phone-1', 'shutdown phone-1', 'delete phone-1'])


if __name__ == '__main__':
    unittest.main()
