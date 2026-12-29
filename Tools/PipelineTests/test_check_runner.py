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

    def checks(self, *suites, jobs='2'):
        env = os.environ.copy()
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

    def rendezvous(self, first, second):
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

    def test_serial_default_and_invalid_inputs(self):
        self.script('logic', 'echo first')
        self.script('today', 'echo second')
        result = self.checks('logic', 'today', jobs=None)
        self.assertEqual(result.returncode, 0)
        self.assertLess(result.stdout.index('first'), result.stdout.index('second'))
        for result in (self.checks('logic', 'missing'), self.checks('logic', jobs='0')):
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('first', result.stdout)
