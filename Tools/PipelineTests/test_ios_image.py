"""An image that can't run the simulator takes one Mac."""
from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
import re
import subprocess
import tempfile
import textwrap
import unittest
from unittest.mock import patch

from test_ci_reuse import TOOLS, scope

WORKFLOW = (TOOLS.parent / '.github/workflows/ci.yml').read_text()


class ImageTests(unittest.TestCase):
    def plan(self, *files, simulator=''):
        output = io.StringIO()
        with patch.dict(os.environ, SIMULATOR=simulator), redirect_stdout(output), redirect_stderr(io.StringIO()):
            scope.main(['--files', *files])
        return dict(line.split('=', 1) for line in output.getvalue().splitlines())

    def test_only_the_first_ios_job_is_requested(self):
        for file, parts in [('OpenlistiOS/App/PhoneRootView.swift', [1, 2, 3, 4]),
                            ('OpenlistiOSUITests/IPadShellUITests.swift', [4]), ('README.md', [1])]:
            full, build = self.plan(file), self.plan(file, simulator='no')
            self.assertEqual(json.loads(full['parts']), parts)
            self.assertEqual(build, full | {'parts': json.dumps(parts[:1])})

    def test_the_scope_and_ios_jobs_name_the_same_image(self):
        images = re.findall(r'== \S*?(\d{8}\.\d{4})\*', WORKFLOW)
        self.assertEqual((len(images), len(set(images))), (2, 1))

    def machine(self, version, assumed='', test=''):
        """The ios job's own check of its Mac: whether it passed, and what it set."""
        script = textwrap.dedent(re.search(r'id: machine\n.*?run: \|\n(.*?)\n        env:', WORKFLOW, re.S)[1])
        with tempfile.NamedTemporaryFile('r') as output:
            env = dict(os.environ, ImageVersion=version, ASSUMED=assumed, IOS_TEST=test, GITHUB_OUTPUT=output.name, GITHUB_ENV=output.name)
            passed = subprocess.run(['bash', '-e', '-c', script], env=env, capture_output=True).returncode == 0
            return passed, output.read().strip()

    def test_what_each_mac_does(self):
        old, new = '20261216.0451.1', '20270110.0012.1'
        self.assertEqual(self.machine(old, 'no'), (True, 'simulator=no'))
        self.assertEqual(self.machine(old, 'no', 'A/b'), (True, 'OPENLIST_IOS_RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-27-2'))
        self.assertEqual(self.machine(new), (True, ''))
        self.assertEqual(self.machine(new, 'no', 'A/b'), (True, ''))
        # The other parts were left out for a Mac this isn't.
        self.assertEqual(self.machine(new, 'no'), (False, ''))
