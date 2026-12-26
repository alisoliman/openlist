"""The one check a merge waits for must never pass for a job that didn't."""
import os
import re
import subprocess
import textwrap
import unittest

from test_ci_reuse import TOOLS, scope

WORKFLOW = (TOOLS.parent / '.github/workflows/ci.yml').read_text()
JOBS = dict(re.findall(r'^  ([\w-]+):\n((?: {4}.*\n|\n)+)', WORKFLOW.split('\njobs:\n')[1], re.M))
DONE = JOBS['done']


def planned(plan):
    """What each job reports when nothing goes wrong."""
    return dict(scope='success', check='skipped' if plan['check'] == 'none' else 'success',
                ios='success' if plan['ios'] == 'true' else 'skipped')


def passes(plan, results):
    """Runs the job's script with the values GitHub would fill in."""
    needs = {f'{job}.result': result for job, result in results.items()}
    if results['scope'] == 'success':
        needs |= {f'scope.outputs.{name}': value for name, value in plan.items()}
    env = {name: re.sub(r'\$\{\{ needs\.([\w.]+) \}\}', lambda use: needs.get(use[1], ''), value)
           for name, value in re.findall(r'^ {10}([A-Z]+): (.+)$', DONE, re.M)}
    script = textwrap.dedent(re.search(r'run: \|\n((?: {10}.*\n)+)', DONE)[1])
    return subprocess.run(['bash', '-e', '-c', script], env=os.environ | env, capture_output=True).returncode == 0


class MergeCheckTests(unittest.TestCase):
    def test_passes_only_when_every_job_ended_as_scope_planned(self):
        plans = [scope.scope([file])[0] for file in (
            'README.md', 'Tools/TodayChecks/main.swift', 'OpenlistiOSUITests/IPadShellUITests.swift',
            '.github/workflows/ci.yml')]
        # Main skips the jobs that the pull request passed.
        plans.append(scope.remaining(plans[-1], {'check', 1, 2, 3, 4}, False))
        for plan in plans:
            good = planned(plan)
            self.assertTrue(passes(plan, good), plan)
            for job in good:
                # A job that never got a machine is "abandoned", also in a matrix whose other jobs passed.
                for result in {'failure', 'cancelled', 'abandoned', 'skipped'} - {good[job]}:
                    with self.subTest(plan=plan, job=job, result=result):
                        self.assertFalse(passes(plan, good | {job: result}))

    def test_waits_for_every_other_job_and_is_never_skipped(self):
        self.assertCountEqual(re.search(r'^    needs: \[(.+)\]$', DONE, re.M)[1].split(', '), JOBS.keys() - {'done'})
        self.assertIn('\n    if: always()\n', DONE)
        # The repository's settings require the name "done".
        self.assertNotRegex(DONE, r'(?m)^    name:')

    def test_warns_when_iphone_and_ipad_tests_did_not_run(self):
        # The step that looks at the image tells the ios job, which tells this one.
        for line in ('id: machine', 'echo "simulator=no" >> "$GITHUB_OUTPUT"',
                     'simulator: ${{ steps.machine.outputs.simulator }}'):
            self.assertIn(f' {line}\n', JOBS['ios'])
        self.assertIn("\n        if: needs.ios.outputs.simulator == 'no'\n", DONE)
