"""What a build on your own Mac gets: a limit on compilers and the shared cache. CI's builds are left alone."""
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
            clean = {key: value for key, value in os.environ.items() if key not in ('GITHUB_ACTIONS', 'OPENLIST_BUILD_JOBS')
                     and not key.startswith('OPENLIST_BUILD_CACHE')}
            # The same start as the scripts that source it, on Linux too.
            return subprocess.run(['bash', '-c', f'set -euo pipefail; OSTYPE=darwin27; source {SCRIPT}; echo ${{LOCAL_BUILD[@]+"${{LOCAL_BUILD[@]}}"}}'],
                                  env={**clean, 'PATH': f'{folder}:{clean["PATH"]}', 'OPENLIST_BUILD_CACHE': 'off', **env},
                                  cwd=folder, capture_output=True, text=True, check=True).stdout.strip()

    def test_one_compiler_for_every_four_gigabytes_but_no_more_than_cores(self):
        for memory, cores, jobs in ((8, 8, 2), (18, 11, 4), (24, 10, 6), (64, 12, 12)):
            self.assertEqual(self.arguments(memory, cores), f'-jobs {jobs} COMPILER_INDEX_STORE_ENABLE=NO')

    def test_you_can_choose_another_number(self):
        self.assertIn('-jobs 8 ', self.arguments(OPENLIST_BUILD_JOBS='8'))
        self.assertIn('-jobs 11 ', self.arguments(OPENLIST_BUILD_JOBS='99'))

    def test_ci_decides_for_itself(self):
        self.assertEqual(self.arguments(GITHUB_ACTIONS='true', OPENLIST_BUILD_CACHE='/cache'), '')

    def test_the_cache_maps_this_checkout_to_one_name(self):
        arguments = self.arguments(OPENLIST_BUILD_CACHE='/cache', OPENLIST_BUILD_CACHE_LIMIT='2G')
        self.assertIn('COMPILATION_CACHE_CAS_PATH=/cache COMPILATION_CACHE_LIMIT_SIZE=2G', arguments)
        self.assertRegex(arguments, r'SWIFT_OTHER_PREFIX_MAPPINGS=/\S+=/\^openlist \$\(DERIVED_DATA_DIR\)=/\^derived')

    def test_a_cache_folder_must_be_a_full_path(self):
        for folder in ('0', 'no', 'cache'):
            with self.assertRaises(subprocess.CalledProcessError):
                self.arguments(OPENLIST_BUILD_CACHE=folder)
