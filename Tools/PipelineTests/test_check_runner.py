"""Exercise the actual CLI with stand-in suites, without requiring Xcode."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


TOOLS = Path(__file__).resolve().parents[1]


class CheckRunnerTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.tools = self.root / 'Tools'
        self.tools.mkdir()
        for name in ('check.sh', 'run-check-suites.py'):
            shutil.copy2(TOOLS / name, self.tools)

    def script(self, suite, body):
        path = self.tools / f'run-{suite}-checks.sh'
        path.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
        path.chmod(0o755)

    def checks(self, *suites, jobs='2', keep_going=False):
        env = os.environ.copy()
        env.pop('OPENLIST_CHECK_KEEP_GOING', None)
        if keep_going:
            env['OPENLIST_CHECK_KEEP_GOING'] = '1'
        if jobs is None:
            env.pop('OPENLIST_CHECK_JOBS', None)
        else:
            env['OPENLIST_CHECK_JOBS'] = jobs
        return subprocess.run(['./Tools/check.sh', *suites], cwd=self.root, env=env,
                              capture_output=True, text=True, timeout=60)

    def test_full_selection_runs_every_suite_once(self):
        suites = re.search(r'SUITES=\(([^)]*)\)', (TOOLS / 'check.sh').read_text())[1].split()
        for suite in suites:
            self.script(suite, f'echo executed-{suite}')
        self.build_script('echo executed-build')
        for args in [(), ('--build', '2.3.4', '17')]:
            result = self.checks(*args)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
            expected = suites + (['build'] if args else [])
            self.assertCountEqual(re.findall(r'^executed-(.+)$', result.stdout, re.M), expected)

    def rendezvous(self, first, second, status=0):
        # A rendezvous makes overlap observable without timing a sleep.
        for suite, other in [(first, second), (second, first)]:
            write = self.build_script if suite == 'build' else lambda body: self.script(suite, body)
            write(f'''
                touch {suite}.started
                for ((i=0; i<200; i++)); do
                    if test -f {other}.started; then break; fi
                    sleep 0.02
                done
                test -f {other}.started
                touch {suite}.finished
                exit {status}
            ''')

    def test_large_and_small_suites_overlap_but_large_suites_never_overlap(self):
        self.rendezvous('today', 'logic')
        self.script('mac-workflow', 'test -f today.finished')
        result = self.checks('today', 'mac-workflow', 'logic')
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertTrue((self.root / 'logic.finished').exists())

    def test_idle_worker_helps_only_with_isolated_fixtures(self):
        self.script('today', 'echo done')
        self.rendezvous('editor', 'widget-snapshot')
        self.script('task-text', 'test -f editor.finished')
        result = self.checks('today', 'editor', 'widget-snapshot', 'task-text')
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertTrue((self.root / 'widget-snapshot.finished').exists())

    def test_long_isolated_suites_go_first_and_overlap_large_ones(self):
        for large, long in [('widget-workbench', 'ios-core'), ('mcp', 'mcp-helper')]:
            self.rendezvous(large, long)
            self.script('logic', f'test -f {long}.started')
            result = self.checks(large, 'logic', long)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def build_script(self, body):
        self.script('build', 'test "$*" = "2.3.4 17"\n' + body)
        (self.tools / 'run-build-checks.sh').rename(self.tools / 'build-release.sh')

    def test_build_overlaps_a_small_suite_but_never_another_large_build(self):
        self.rendezvous('build', 'editor')
        self.script('today', 'test -f build.finished')
        result = self.checks('--build', '2.3.4', '17', 'editor', 'today', jobs=None)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn('Mac release build passed', result.stdout)
        self.assertTrue((self.root / 'editor.finished').exists())

    def test_build_honors_serial_and_invalid_worker_settings(self):
        self.script('editor', 'touch checked')
        self.build_script('test -f checked && echo built')
        result = self.checks('--build', '2.3.4', '17', 'editor', jobs='1')
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertEqual(result.stdout.count('built'), 1)
        result = self.checks('--build', '2.3.4', '17', 'editor', jobs='3')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('built', result.stdout)

    def test_build_and_suite_must_both_pass(self):
        for build, suite in [(17, 0), (0, 18)]:
            self.build_script(f'exit {build}')
            self.script('editor', f'exit {suite}')
            result = self.checks('--build', '2.3.4', '17', 'editor')
            self.assertEqual(result.returncode, build or suite, result.stderr + result.stdout)
        for args in [(), ('2.3.4',), ('', '17'), ('2.3.4', ''), ('2.3.4', '17', 'missing')]:
            result = self.checks('--build', *args)
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('Running ', result.stdout)

    def test_failure_retains_diagnostics_and_stops_queued_work(self):
        for failing, queued in [('today', 'mac-workflow'), ('editor', 'task-text')]:
            self.script(failing, 'echo failed-fixture >&2\nexit 17')
            self.script(queued, 'touch should-not-start')
            result = self.checks(failing, queued)
            self.assertEqual(result.returncode, 17)
            self.assertIn('failed-fixture', result.stdout)
            self.assertIn(f'{failing} checks failed', result.stdout)
            self.assertFalse((self.root / 'should-not-start').exists())

    def stub(self, status, *names):
        # Each notes that it ran, so that running one twice shows.
        for name in names:
            write = self.build_script if name == 'build' else lambda body: self.script(name, body)
            write(f'echo {name} >> ran\necho output-of-{name}\nexit {status}')

    def assert_ran(self, names, one_by_one=True):
        log = self.root / 'ran'
        ran = log.read_text().split()
        log.unlink()
        if one_by_one:
            self.assertEqual(ran, names)
        else:
            self.assertCountEqual(ran, names)

    def assert_ends(self, result, *lines):
        self.assertEqual(result.stdout.splitlines()[-len(lines):], list(lines), result.stderr + result.stdout)

    def test_keep_going_runs_the_rest_and_names_what_failed(self):
        self.stub(17, 'today')
        self.stub(18, 'editor')
        self.stub(0, 'mac-workflow', 'task-text')
        suites = ['today', 'mac-workflow', 'editor', 'task-text']
        for jobs in (None, '1', '2'):
            with self.subTest(jobs=jobs):
                result = self.checks(*suites, jobs=jobs, keep_going=True)
                self.assertEqual(result.returncode, 17)
                self.assert_ran(suites, one_by_one=jobs != '2')
                self.assertIn('output-of-today', result.stdout)
                self.assertIn('output-of-editor', result.stdout)
                self.assert_ends(result, '', 'Failed: today, editor',
                                 'Rerun what failed: ./Tools/check.sh today editor')

    def test_keep_going_names_a_failed_build_and_reruns_only_what_failed(self):
        self.stub(0, 'logic')
        for jobs, statuses, named, rerun in [
                ('1', {'today': 18, 'build': 17}, 'today, Mac release build', 'check.sh --build 2.3.4 17 today'),
                (None, {'build': 17, 'today': 18}, 'Mac release build, today', 'check.sh --build 2.3.4 17 today'),
                ('1', {'today': 18, 'build': 0}, 'today', 'check.sh today'),
                (None, {'build': 17, 'today': 0}, 'Mac release build', 'build-release.sh 2.3.4 17')]:
            with self.subTest(jobs=jobs, statuses=statuses):
                for name, status in statuses.items():
                    self.stub(status, name)
                failed = [name for name, status in statuses.items() if status]
                result = self.checks('--build', '2.3.4', '17', 'today', 'logic', jobs=jobs, keep_going=True)
                self.assertEqual(result.returncode, statuses[failed[0]])
                self.assert_ran(['today', 'logic', 'build'], one_by_one=jobs == '1')
                self.assert_ends(result, '', f'Failed: {named}', f'Rerun what failed: ./Tools/{rerun}')
                # The command itself has to run those and nothing else.
                subprocess.run(f'./Tools/{rerun}'.split(), cwd=self.root, capture_output=True, timeout=60,
                               env=dict(os.environ, OPENLIST_CHECK_KEEP_GOING='1'))
                self.assert_ran(failed, one_by_one=False)

    def test_keep_going_stops_after_five_and_names_what_never_ran(self):
        broken = ['logic', 'editor', 'capture', 'voice', 'trash', 'search']
        self.stub(9, *broken)
        self.stub(0, 'today', 'build')
        for build, unbuilt in [((), ''), (('--build', '2.3.4', '17'), ', Mac release build')]:
            result = self.checks(*build, *broken, 'today', jobs='1', keep_going=True)
            self.assertEqual(result.returncode, 9)
            self.assert_ran(broken[:5])
            self.assert_ends(result, '', 'Failed: logic, editor, capture, voice, trash',
                             f'Not run, after 5 failures: search, today{unbuilt}',
                             ' '.join(['Rerun both: ./Tools/check.sh', *build, *broken, 'today']))

    def test_keep_going_counts_the_build_and_both_workers_towards_the_five(self):
        large = ['widget-workbench', 'today', 'next-pages', 'mac-workflow', 'mcp']
        small = ['editor', 'capture', 'voice', 'trash', 'inbox']
        self.stub(9, 'build', *large, *small, 'logic')
        result = self.checks('--build', '2.3.4', '17', *large, jobs=None, keep_going=True)
        self.assert_ran(['build', *large[:4]])
        self.assert_ends(result, 'Not run, after 5 failures: mcp',
                         ' '.join(['Rerun both: ./Tools/check.sh --build 2.3.4 17', *large]))
        # Four have failed when these two overlap, so one is the fifth and the other a sixth.
        self.rendezvous('next-pages', 'capture', status=9)
        result = self.checks('--build', '2.3.4', '17', *large, *small, 'logic', jobs=None, keep_going=True)
        failed, left = [*large[:3], *small[:2]], [*large[3:], *small[2:], 'logic']
        self.assert_ends(result, '', f'Failed: Mac release build, {", ".join(failed)}',
                         f'Not run, after 6 failures: {", ".join(left)}',
                         ' '.join(['Rerun both: ./Tools/check.sh --build 2.3.4 17', *failed, *left]))

    def test_keep_going_counts_a_script_that_cannot_start(self):
        self.stub(0, 'logic', 'today')
        (self.tools / 'run-logic-checks.sh').write_text('#!/no/such/shell\n')
        result = self.checks('logic', 'today', jobs='1', keep_going=True)
        self.assertNotEqual(result.returncode, 0)
        self.assert_ran(['today'])
        self.assertIn('No such file', result.stdout)
        self.assert_ends(result, '', 'Failed: logic', 'Rerun what failed: ./Tools/check.sh logic')

    def test_keep_going_starts_nothing_after_ctrl_c(self):
        # Only the suite gets the signal, as if the runner hadn't noticed its own yet.
        # Bash's `kill -INT $$` does nothing when these tests run in the background.
        interrupt = 'import signal as s; s.signal(s.SIGINT, s.SIG_DFL); s.raise_signal(s.SIGINT)'
        self.script('logic', f'exec python3 -c "{interrupt}"')
        self.stub(0, 'today')
        result = self.checks('logic', 'today', jobs='1', keep_going=True)
        self.assertIn('logic checks failed (-2)', result.stdout)
        self.assertNotIn('Running today', result.stdout)

    def test_nothing_is_added_when_all_pass_or_without_the_variable(self):
        for status, keep_going in [(0, True), (9, False)]:
            self.stub(status, 'logic')
            result = self.checks('logic', keep_going=keep_going)
            self.assertEqual(result.returncode, status)
            self.assertNotRegex(result.stdout, 'Failed|Not run|Rerun')

    def test_serial_default_and_invalid_inputs(self):
        self.script('logic', 'echo first')
        self.script('today', 'echo second')
        result = self.checks('logic', 'today', jobs=None)
        self.assertEqual(result.returncode, 0)
        self.assertLess(result.stdout.index('first'), result.stdout.index('second'))
        for result in (self.checks('logic', 'missing'), self.checks('logic', jobs='0')):
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('first', result.stdout)
