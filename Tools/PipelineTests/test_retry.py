"""CI is asked again only when GitHub had no Mac for every job that didn't pass."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

WORKFLOW = Path(__file__).resolve().parents[2] / '.github/workflows/retry.yml'
GH = '''#!/bin/bash
[[ "$1 $2" == "run rerun" ]] && { echo rerun; exit; }
if [[ "$2" == */jobs* ]]; then echo "$JOBS"; elif [[ "$2" == */pulls\\?* ]]; then echo "$OPEN"; else echo "[]"; fi | jq -r "$4"
'''


def job(name, conclusion, runner, label='xcode-27'):
    return dict(name=name, conclusion=conclusion, runner_id=runner, labels=[label])


PASSED, LOST, FAILED = job('check', 'success', 7), job('ios (1/3)', 'cancelled', 0), job('check', 'failure', 8)


class RetryTests(unittest.TestCase):
    def reruns(self, *jobs, event='push', head='a'):
        script = textwrap.dedent(WORKFLOW.read_text().split('run: |\n', 1)[1])
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, 'gh').write_text(GH)
            Path(folder, 'gh').chmod(0o755)
            env = dict(os.environ, PATH=f'{folder}:' + os.environ['PATH'], GH_REPO='o/r', RUN='1', SHA='a', EVENT=event,
                       JOBS=json.dumps(dict(jobs=jobs)), OPEN=json.dumps([dict(state='open', head=dict(sha=head))]))
            result = subprocess.run(['bash', '-e', '-c', script], env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.endswith('rerun\n')

    def test_only_a_run_without_a_real_failure_is_asked_again(self):
        self.assertTrue(self.reruns(PASSED, LOST))
        self.assertFalse(self.reruns(PASSED))
        self.assertFalse(self.reruns(FAILED, LOST))
        self.assertFalse(self.reruns(job('check', 'cancelled', 9), LOST))
        # A job on Linux that fails because the Macs were lost is no failure of its own.
        self.assertTrue(self.reruns(LOST, job('done', 'failure', 10, 'ubuntu-latest')))

    def test_a_pull_request_is_asked_again_only_at_its_newest_commit(self):
        self.assertTrue(self.reruns(LOST, event='pull_request'))
        self.assertFalse(self.reruns(LOST, event='pull_request', head='b'))
