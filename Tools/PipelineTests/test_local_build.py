"""A build on your own Mac starts as many compilers as its memory allows. CI's builds are left alone."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'local-build.sh'


class LocalBuildTests(unittest.TestCase):
    def arguments(self, memory=18, cores=11, **env):
        with tempfile.TemporaryDirectory() as folder:
            tool = Path(folder, 'sysctl')
            tool.write_text(f'#!/bin/bash\n[[ $2 == hw.memsize ]] && echo {memory * 2 ** 30} || echo {cores}\n')
            tool.chmod(0o755)
            clean = {key: value for key, value in os.environ.items() if key not in ('GITHUB_ACTIONS', 'OPENLIST_BUILD_JOBS')}
            # The same start as the scripts that source it, on Linux too.
            return subprocess.run(['bash', '-c', f'set -euo pipefail; OSTYPE=darwin27; source {SCRIPT}; echo ${{LOCAL_BUILD[@]+"${{LOCAL_BUILD[@]}}"}}'],
                                  env={**clean, 'PATH': f'{folder}:{clean["PATH"]}', **env}, capture_output=True, text=True, check=True).stdout.strip()

    def test_one_compiler_for_every_four_gigabytes_but_no_more_than_cores(self):
        for memory, cores, jobs in ((8, 8, 2), (18, 11, 4), (24, 10, 6), (64, 12, 12)):
            self.assertEqual(self.arguments(memory, cores), f'-jobs {jobs} COMPILER_INDEX_STORE_ENABLE=NO')

    def test_you_can_choose_another_number(self):
        self.assertIn('-jobs 8 ', self.arguments(OPENLIST_BUILD_JOBS='8'))
        self.assertIn('-jobs 11 ', self.arguments(OPENLIST_BUILD_JOBS='99'))

    def test_ci_decides_for_itself(self):
        self.assertEqual(self.arguments(GITHUB_ACTIONS='true'), '')
