"""Simulator runs take turns, and start only when the Mac has room for one.

Stand-ins replace Xcode, the free disk space and the Mac's memory. Linux has no
lockf, so flock stands in for it there."""
import contextlib
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
BOOTED = '    iPad Pro 11-inch (M5) (0000-AAAA) (Booted) \n'
XCRUN = '''echo "xcrun $*" >> "$FAKE_MAC/calls"
if [[ -n "${HANGS:-}" && "$*" == "$HANGS"* ]]; then echo $$ > "$FAKE_MAC/child"; exec /bin/sleep 300; fi
case "$*" in
    "simctl list devices") printf -- '-- iOS 27.0 --\\n    iPhone (0000-BBBB) (Shutdown) \\n'; cat "$FAKE_MAC/booted" ;;
    "simctl list runtimes") echo com.apple.CoreSimulator.SimRuntime.iOS-27-0 ;;
    "simctl list runtimes -j") echo '{"runtimes": [{"platform": "iOS", "version": "27.0", "isAvailable": true,
        "identifier": "ios", "supportedDeviceTypes": [{"identifier": "phone"}]}]}' ;;
    "simctl list devicetypes -j") echo '{"devicetypes": [{"identifier": "phone", "name": "iPhone"}]}' ;;
    "simctl create"*) echo 0000-CCCC ;;
    "xcresulttool get"*) echo '{"testNodes": []}' ;;
esac'''
# The tests take a screenshot, nearly fill the disk and go on until they are stopped
# twice, as a busy xcodebuild takes a while to end. With LOST, every run first reports
# a lost simulator, and the first LOST runs end with that.
XCODEBUILD = '''echo "xcodebuild $*" >> "$FAKE_MAC/calls"
if [[ "$1" == -xctestrun ]]; then
    if [[ -n "${LOST:-}" ]]; then
        echo "The test runner hung before establishing connection."
        if (( $(grep -c "^xcodebuild -xctestrun" "$FAKE_MAC/calls") <= LOST )); then exit 70; fi
    fi
    shots=${TEST_RUNNER_OPENLIST_CAPTURE_DIR:-$FAKE_MAC/shots}
    mkdir -p "$shots"
    echo picture > "$shots/01-today.png"
    echo 0.9 > "$FAKE_MAC/free"
    trap 'trap - TERM' TERM
    for ((i = 0; i < 600; i++)); do sleep 1; done
fi
[[ -z "${BROKEN:-}" ]] || exit 1
mkdir -p build/ios/DerivedData/Build/Products
touch build/ios/DerivedData/Build/Products/OpenlistiOS_iphonesimulator27.0-arm64.xctestrun'''
# The checkout and the home folder can be on different disks.
DF = '''echo Filesystem
for path in "${@:2}"; do
    awk -v path="$path" '{ print "disk", 0, 0, (path == "." ? $1 : $NF) * 1048576 }' "$FAKE_MAC/free"
done'''


class SimulatorTurnTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        (self.root / 'bin').mkdir()
        for name, body in [('sleep', 'exec /bin/sleep 0.05'), ('xcrun', XCRUN), ('xcodebuild', XCODEBUILD), ('df', DF),
                           ('sysctl', 'echo $((MEMORY * 1073741824))'), ('lockf', 'exec flock -n "$4"')]:
            if name == 'lockf' and shutil.which(name):
                continue
            path = self.root / 'bin' / name
            path.write_text(f'#!/bin/bash\n{body}\n')
            path.chmod(0o755)
        self.mac()
        # Without the settings of the developer or the CI job that runs these tests.
        self.env = {name: value for name, value in os.environ.items() if not name.startswith(('OPENLIST_', 'GITHUB_'))}
        self.env.update(FAKE_MAC=str(self.root), MEMORY='18', PATH=f'{self.root}/bin:{os.environ["PATH"]}')

    def mac(self, free=100, booted=''):
        """Sets the free gigabytes and the booted simulators. With None, simctl fails."""
        (self.root / 'free').write_text(f'{free}\n')
        (self.root / 'booted').write_text(booted or '')
        if booted is None:
            (self.root / 'booted').unlink()

    def checkout(self, name, limit=900):
        """A checkout whose scripts use a lock of this test's own and wait seconds, not minutes."""
        checkout = self.root / name
        if not checkout.exists():
            (checkout / 'Tools').mkdir(parents=True)
            scripts = ['run-ios-checks.sh', 'ios-test-run.py', 'ios-test-focus.py', 'capture-screens.sh', 'make-rich-text-fixtures.sh']
            for script in scripts:
                shutil.copy(TOOLS / script, checkout / 'Tools')
                # What it sources comes along.
                scripts += re.findall(r'^ *source Tools/(\S+)', (TOOLS / script).read_text(), re.M)
            text = (TOOLS / 'ios-simulator.sh').read_text()
            for real, ours in [('/private/tmp/', f'{self.root}/'), ('waited % 300', 'waited % 10'), ('7200', str(limit))]:
                self.assertEqual(text.count(real), 1, real)
                text = text.replace(real, ours)
            (checkout / 'Tools/ios-simulator.sh').write_text(text)
            # The stand-in for Xcode builds no app that this could check.
            (checkout / 'Tools/verify-ios-build.py').write_text('')
            gallery = checkout / 'OpenlistiOSUITests/CaptureGalleryUITests.swift'
            gallery.parent.mkdir()
            gallery.write_text('func test01_today()\nfunc test02_inbox()\n')
        return checkout

    def start(self, name, script='own.sh', *args, then='', **env):
        """Starts one of the scripts, or a small one that takes its turn, notes that and does `then`.
        IF_REFUSED is what the small one does without a turn. It can `stay` until a file named done appears."""
        checkout = self.checkout(name)
        (checkout / 'Tools/own.sh').write_text(
            'set -euo pipefail\ncd "$(dirname "$0")/.."\nsource Tools/ios-simulator.sh\n'
            'take_simulator_turn || ${IF_REFUSED:-exit 1}\n'
            'stay() { for ((i = 0; i < 2000; i++)); do if [[ -f done ]]; then break; fi; sleep 1; done; }\n'
            f'echo {name} starts >> "$FAKE_MAC/order"\n{then}\n')
        with (self.root / f'{name}.log').open('w') as log:
            process = subprocess.Popen(['/bin/bash', f'Tools/{script}', *args], cwd=checkout, env={**self.env, **env},
                                       stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, start_new_session=True,
                                       # Under nohup a hangup is ignored, and bash can't undo that itself.
                                       preexec_fn=lambda: signal.signal(signal.SIGHUP, signal.SIG_DFL))
        self.addCleanup(process.wait)
        self.addCleanup(self.signal, process, signal.SIGKILL)
        return process

    def signal(self, process, number):
        """Reaches the script and what it started, as Ctrl-C does."""
        with contextlib.suppress(OSError):
            os.killpg(process.pid, number)

    def finish(self, name, *args, **env):
        """Runs a script to its end: whether it succeeded, what it printed and what it asked of Xcode."""
        (self.root / 'calls').write_text('')
        succeeded = self.start(name, *args, **env).wait(300) == 0
        return succeeded, self.read(f'{name}.log'), self.read('calls')

    def read(self, name):
        path = self.root / name
        return path.read_text() if path.exists() else ''

    def until(self, condition):
        deadline = time.monotonic() + 300
        while not condition():
            self.assertLess(time.monotonic(), deadline, [log.read_text() for log in self.root.glob('*.log')])
            time.sleep(0.02)

    def hold_the_turn(self):
        lock = (self.root / f'openlist-simulator-{os.getuid()}.lock').open('w')
        self.addCleanup(lock.close)
        fcntl.flock(lock, fcntl.LOCK_EX)
        print('a run that hangs', file=lock, flush=True)

    def test_a_second_run_waits_for_the_first_and_says_who_that_is(self):
        first = self.start('one', then='stay; echo one ends >> "$FAKE_MAC/order"')
        self.until(lambda: self.read('order'))
        # A turn that something else left in the environment has ended with its script.
        ended = subprocess.Popen(['true'])
        ended.wait()
        second = self.start('two', OPENLIST_SIMULATOR_TURN=str(ended.pid))
        self.until(lambda: self.read('two.log').count('\n') > 1)
        for line in self.read('two.log').splitlines():
            self.assertIn(f'Waiting for another simulator run to end: own.sh in {self.root}/one (pid {first.pid}, since', line)
        (self.root / 'one/done').touch()
        # The first one's parent, this test, hasn't collected it, so it is a zombie.
        self.assertEqual(second.wait(300), 0)
        self.assertEqual(self.read('order').splitlines(), ['one starts', 'one ends', 'two starts'])

    def test_a_killed_run_frees_the_turn_though_a_program_it_started_lives_on(self):
        # The other one is killed earlier, while simctl lists the simulators and doesn't answer.
        for run in dict(then='/bin/sleep 300 & echo $! > "$FAKE_MAC/child"; stay'), dict(HANGS='simctl list devices'):
            with self.subTest(run):
                first = self.start('one', **run)
                self.until(lambda: self.read('child').endswith('\n'))
                second = self.start('two')
                self.until(lambda: 'Waiting' in self.read('two.log'))
                first.kill()
                first.wait()
                self.assertEqual(second.wait(300), 0)
                os.kill(int(self.read('child')), 0)  # This fails if it has ended.
                (self.root / 'child').unlink()

    def test_a_stopped_run_keeps_the_turn_until_it_has_cleaned_up(self):
        note = 'echo one {} >> "$FAKE_MAC/order"'
        for number in signal.SIGTERM, signal.SIGHUP:
            with self.subTest(number):
                first = self.start('one', then=f"trap '{note.format('cleans up')}; stay; {note.format('ends')}' EXIT; stay")
                self.until(lambda: self.read('order'))
                second = self.start('two')
                self.until(lambda: 'Waiting' in self.read('two.log'))
                self.signal(first, number)
                self.until(lambda: 'cleans up' in self.read('order'))
                so_far = self.read('two.log').count('Waiting')
                self.until(lambda: second.poll() is not None or self.read('two.log').count('Waiting') > so_far + 1)
                (self.root / 'one/done').touch()
                self.assertEqual(second.wait(300), 0)
                self.assertEqual(self.read('order').splitlines(), ['one starts', 'one cleans up', 'one ends', 'two starts'])
                (self.root / 'one/done').unlink()
                (self.root / 'order').unlink()

    def test_what_a_run_starts_shares_its_turn(self):
        nested = '[[ -n "${NESTED:-}" ]] || { NESTED=1 /bin/bash Tools/own.sh & wait; }'
        self.assertEqual(self.finish('one', then=nested)[:2], (True, ''))
        self.assertEqual(self.read('order').splitlines(), ['one starts'] * 2)

    def test_gives_up_after_two_hours_and_leaves_the_other_runs_files_alone(self):
        self.hold_the_turn()
        checkout = self.checkout('one', limit=10)
        # The other run can be in the same checkout.
        for name in ['build/ios/Tests.xcresult', 'build/ios/test.log', 'build/capture/iphone-light/test.log',
                     'build/capture/stopped', 'shots/iphone-light/01-today.png', 'shots/mac-light/01-today.png',
                     'shots/index.json']:
            (checkout / name).parent.mkdir(parents=True, exist_ok=True)
            (checkout / name).write_text('in use')

        def files():
            return {path: path.read_text() for folder in ('build', 'shots') for path in (checkout / folder).rglob('*') if path.is_file()}

        before = files()
        for script in [('run-ios-checks.sh',), ('run-ios-checks.sh', '--test-without-building'),
                       ('capture-screens.sh', 'shots', 'iphone'), ('capture-screens.sh', 'shots')]:
            with self.subTest(script):
                succeeded, log, calls = self.finish('one', *script)
                self.assertFalse(succeeded)
                self.assertIn('Gave up after waiting two hours for another simulator run: a run that hangs. If it is stuck', log)
                hint = "The Mac's screens need no simulator: Tools/capture-screens.sh shots mac"
                self.assertEqual(hint in log, script == ('capture-screens.sh', 'shots'))
                self.assertNotRegex(calls, 'xcodebuild|simctl create')
                self.assertEqual(files(), before)

    def test_refuses_before_building_and_says_how_to_go_on(self):
        disk, named = 'Only 3 GB of disk is free', 'Already booted on this Mac: iPad Pro 11-inch (M5) (0000-AAAA)'
        less, beside = ['OPENLIST_IOS_MIN_FREE_GB=3'], ['OPENLIST_IOS_ALLOW_BOOTED=1']
        for mac, env, starts, message, offers in [
            (dict(free='3.5 100'), {}, False, disk, less),
            (dict(free='100 3.5'), {}, False, disk, less),
            (dict(free=3.5), {'OPENLIST_IOS_MIN_FREE_GB': '3'}, True, '', []),
            (dict(free=3.5), {'OPENLIST_IOS_MIN_FREE_GB': '2.5'}, False, disk, less),
            # The tests would be stopped at once, so no way to go on is offered.
            (dict(free=0.9), {}, False, 'Only 0 GB of disk is free', []),
            (dict(booted=BOOTED), {}, False, named, beside),
            (dict(booted=BOOTED.replace('Booted', 'Booting')), {}, False, named, beside),
            (dict(booted=BOOTED), {'OPENLIST_IOS_ALLOW_BOOTED': '1'}, True, named, []),
            (dict(booted=BOOTED), {'MEMORY': '32'}, True, named, []),
            (dict(booted=BOOTED), {'OPENLIST_IOS_UDID': '0000-aaaa'}, True, '', []),
            (dict(booted=BOOTED * 2), {'OPENLIST_IOS_UDID': '0000-BBBB'}, False, named + ', iPad Pro', beside),
            (dict(booted=None), {}, False, "Couldn't check the disk and the booted simulators", []),
        ]:
            with self.subTest(mac=mac, env=env):
                self.mac(**mac)
                succeeded, log, calls = self.finish('one', 'run-ios-checks.sh', BROKEN='1', **env)
                self.assertFalse(succeeded)
                self.assertEqual('xcodebuild' in calls, starts, log)
                self.assertIn(message, log)
                self.assertEqual(re.findall(r'(OPENLIST_IOS_\w+=\d+) to go on', log), offers)
                self.assertEqual('disk' in log or 'booted' in log, message != '', log)

    def test_every_script_refuses_beside_another_simulator(self):
        self.mac(booted=BOOTED)
        for script, build in [(('run-ios-checks.sh',), 'xcodebuild'), (('capture-screens.sh', 'shots', 'iphone'), 'xcodebuild'),
                              (('make-rich-text-fixtures.sh',), 'xcrun swiftc')]:
            # Only the first can use the simulator that OPENLIST_IOS_UDID names.
            for env, starts in [({}, False), ({'OPENLIST_IOS_ALLOW_BOOTED': '1'}, True),
                                ({'OPENLIST_IOS_UDID': '0000-AAAA'}, script[0] == 'run-ios-checks.sh')]:
                with self.subTest(script=script, env=env):
                    succeeded, log, calls = self.finish('one', *script, BROKEN='1', **env)
                    self.assertFalse(succeeded)
                    self.assertEqual(build in calls, starts, log)

    def test_a_refused_script_that_goes_on_leaves_the_turn_to_others(self):
        self.mac(free=1)
        self.start('one', then='stay', IF_REFUSED='true')
        self.until(lambda: self.read('order'))
        self.assertNotIn('Waiting', self.finish('two')[1])

    def test_github_runs_skip_it_all(self):
        self.hold_the_turn()
        self.mac(free=0, booted=BOOTED)
        self.assertEqual(self.finish('one', GITHUB_ACTIONS='true'), (True, '', ''))

    def test_a_run_that_only_builds_needs_no_turn_and_no_room(self):
        self.hold_the_turn()
        self.mac(free=0, booted=BOOTED)
        succeeded, log, calls = self.finish('one', 'run-ios-checks.sh', '--build-for-testing')
        self.assertTrue(succeeded, log)
        self.assertRegex(calls, r'^xcodebuild .* build-for-testing\n$')

    def test_a_missing_runtime_is_reported_without_a_wait(self):
        self.hold_the_turn()
        succeeded, log, _ = self.finish('one', 'run-ios-checks.sh', OPENLIST_IOS_RUNTIME='iOS-26')
        self.assertFalse(succeeded)
        self.assertIn('simulator runtime is missing', log)
        self.assertNotIn('Waiting', log)

    def test_stops_the_tests_before_they_fill_the_disk(self):
        for mode in [(), ('--test-without-building',)]:
            with self.subTest(mode):
                self.mac()
                succeeded, log, calls = self.finish('one', 'run-ios-checks.sh', *mode)
                self.assertFalse(succeeded)
                self.assertEqual(log.count('Stopped the tests when the disk had under 1 GB free'), 1)
                self.assertIn('simctl delete 0000-CCCC', calls)

    def test_a_lost_simulator_is_replaced_in_the_same_turn_unless_the_disk_is_nearly_full(self):
        # The first simulator is lost while there is room for another, or as the disk fills.
        for lost, simulators in [('1', 2), ('0', 1)]:
            with self.subTest(lost=lost):
                self.mac()
                succeeded, log, calls = self.finish('one', 'run-ios-checks.sh', LOST=lost)
                self.assertFalse(succeeded)
                self.assertEqual(log.count('Stopped the tests when the disk had under 1 GB free'), 1)
                # A turn starts with one look at the other simulators.
                counts = [calls.count(call) for call in ('simctl list devices\n', 'simctl create', 'xcodebuild -xctestrun')]
                self.assertEqual(counts, [1, simulators, simulators])

    def test_a_capture_starts_nothing_more_once_the_disk_is_nearly_full(self):
        work = self.checkout('one') / 'build/capture'
        work.mkdir(parents=True)
        for name in 'stopped', 'ios-failed':
            (work / name).write_text('why an earlier capture ended')
        succeeded, log, calls = self.finish('one', 'capture-screens.sh', 'shots', 'ios',
                                            OPENLIST_CAPTURE_IPHONE='phone', OPENLIST_CAPTURE_IPAD='phone')
        self.assertTrue(succeeded)
        self.assertIn('Stopped the tests when the disk had under 1 GB free', log)
        self.assertEqual((calls.count('simctl create'), calls.count('xcodebuild -xctestrun')), (1, 1))
        index = json.loads(self.read('one/shots/index.json'))
        self.assertEqual([file['path'] for file in index['files']], ['iphone-light/01-today.png'])
        self.assertEqual({failure['reason'].split(';')[0] for failure in index['failures']},
                         {'Stopped the tests when the disk had under 1 GB free'})
        self.assertEqual(len({failure['variant'] for failure in index['failures']}), 6)

    def test_a_stopped_capture_deletes_its_simulator(self):
        # Left booted, it would keep the next run on a small Mac from starting.
        capture = self.start('one', 'capture-screens.sh', 'shots', 'iphone',
                             OPENLIST_CAPTURE_IPHONE='phone', HANGS='simctl bootstatus')
        self.until(lambda: self.read('child'))
        self.signal(capture, signal.SIGTERM)
        capture.wait(300)
        self.assertIn('simctl delete 0000-CCCC', self.read('calls'))
