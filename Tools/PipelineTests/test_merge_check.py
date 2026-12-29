"""The one check a merge waits for must never pass for a job that didn't."""
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import textwrap
import unittest

# Unlike `discover`, running this file alone doesn't put its folder on the path.
sys.path.insert(0, str(Path(__file__).parent))
from test_ci_reuse import TOOLS, scope

WORKFLOW = (TOOLS.parent / '.github/workflows/ci.yml').read_text()
# Every line indented by two spaces starts a job, however its name is written.
JOBS = dict(re.findall(r'^  ([^\s#:]+).*\n((?: {4}.*\n|\n)*)', WORKFLOW.split('\njobs:\n')[1], re.M))
DONE = JOBS['done']

PLANS = [scope.scope([file])[0] for file in (
    'README.md', 'Tools/TodayChecks/main.swift', 'OpenlistiOS/App/PhoneRootView.swift',
    'OpenlistiOSUITests/IPadShellUITests.swift', '.github/workflows/ci.yml')]
# Main leaves out what the pull request passed: check and all devices, some, all but one, or none.
PLANS += [scope.remaining(PLANS[-1], {'check', *devices}, False)
          for devices in ((1, 2, 3, 4), (1, 2), (2, 3, 4), (1, 3, 4), (1, 2, 4), ())]
RUNS = [(plan, image) for plan in PLANS for image in ('yes', 'no', '')]


def holds(condition, needs):
    """GitHub's answer to one of the workflow's own conditions, in a run nobody cancelled."""
    python = re.sub(r'needs\.([\w.-]+)', lambda use: repr(needs.get(use[1], '')), condition)
    for github, same in (('${{', ''), ('}}', ''), ('!cancelled()', 'True'), ('&&', 'and'), ('||', 'or')):
        python = python.replace(github, same)
    return eval(f'({python})', {'contains': lambda text, part: part in text})


def planned(plan, image):
    """What done learns when nothing goes wrong and a build says this about its image."""
    needs = {'scope.result': 'success'} | {f'scope.outputs.{name}': value for name, value in plan.items()}
    for job in ('check', 'ios-build', 'ios'):
        starts = holds(re.search(r'^    if: (?:>-\n)?(.+(?:\n {6}.+)*)', JOBS[job], re.M)[1], needs)
        needs[f'{job}.result'] = 'success' if starts else 'skipped'
        build = re.search(r'\n(?: {8}if: (.+)\n)? {8}id: build\n', JOBS[job])
        if starts and build and holds(build[1] or 'True', needs):
            needs[f'{job}.outputs.simulator'] = image
    return needs


def passing(cases):
    """The cases in which the job's script passes, with the values GitHub would fill in."""
    script = textwrap.dedent(re.search(r'run: \|\n((?: {10}.*\n)+)', DONE)[1])
    values = re.findall(r'^ {10}(\w+): \$\{\{ needs\.([\w.-]+) \}\}$', DONE, re.M)
    runs = ''
    for needs in cases:
        given = ''.join(f'{name}={shlex.quote(needs.get(value, ""))}\n' for name, value in values)
        runs += f'(set -e\n{given}{script}) > /dev/null\necho $?\n'
    ends = subprocess.run(['bash'], input=runs, capture_output=True, text=True).stdout.split()
    assert len(ends) == len(cases)
    return [needs for needs, end in zip(cases, ends) if end == '0']


class MergeCheckTests(unittest.TestCase):
    def test_passes_only_when_every_job_ended_as_scope_planned(self):
        good = [planned(plan, image) for plan, image in RUNS]
        self.assertEqual(passing(good), good)
        # A job that never got a machine is "abandoned", also in a matrix whose other jobs passed.
        bad = [needs | {f'{job}.result': result} for needs in good for job in ('scope', 'check', 'ios-build', 'ios')
               for result in ('failure', 'cancelled', 'abandoned', 'skipped', '') if result != needs[f'{job}.result']]
        # A skip that nobody explained.
        bad += [{name: value for name, value in needs.items() if name.endswith('.result')}
                for needs in good if 'skipped' in needs.values()]
        self.assertEqual(passing(bad), [])

    def test_waits_for_every_other_job_and_is_never_skipped(self):
        self.assertCountEqual(re.search(r'^    needs: \[(.+)\]$', DONE, re.M)[1].split(', '), JOBS.keys() - {'done'})
        self.assertIn('\n    if: always()\n', DONE)
        # The other condition is the warning's: the step that decides has none.
        self.assertEqual(len(re.findall(r'\bif\W*:', DONE)), 2)
        # GitHub calls a failure that is allowed a success, also in the jobs that done waits for.
        self.assertEqual(re.findall('.*continue-on-error.*', WORKFLOW), [])
        # The repository's settings require the name "done".
        self.assertNotRegex(DONE, r'(?m)^    name:')

    def test_only_a_single_job_builds_for_its_selected_device(self):
        # A shared build has to include both bundles. A lone job can omit unit
        # tests only when its build and test steps select the same partition.
        self.assertNotIn('OPENLIST_IOS_PART:', JOBS['ios-build'])
        build, tests = JOBS['ios'].split('      - name: iOS unit and UI tests\n')
        part = r'^ +OPENLIST_IOS_PART: (.+)$'
        selected = re.findall(part, tests, re.M)
        self.assertEqual(len(selected), 1)
        self.assertIn('matrix.part', selected[0])
        self.assertEqual(re.findall(part, build, re.M), selected)

    def test_warns_when_iphone_and_ipad_tests_did_not_run(self):
        warning = re.search(r'\n {8}if: (.+)\n {8}run: \|\n {10}echo "::warning ', DONE)[1]
        for plan, image in RUNS:
            with self.subTest(plan=plan, image=image):
                needs = planned(plan, image)
                self.assertEqual(holds(warning, needs), plan['ios'] == 'true' and image == 'no')
                # The parts of the ios job share one output, so only a lone part may set it.
                if 'ios.outputs.simulator' in needs:
                    self.assertEqual(len(json.loads(plan['parts'])), 1)
        # The step that builds tells its job, which tells this one.
        for lines in ('\n        id: build\n        run: ./Tools/run-ios-checks.sh --build-for-testing\n',
                      '\n      simulator: ${{ steps.build.outputs.simulator }}\n'):
            for job in ('ios-build', 'ios'):
                self.assertIn(lines, JOBS[job])
