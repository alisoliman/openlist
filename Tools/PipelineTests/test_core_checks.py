"""Check that the store suites share one compile and keep their media apart, without an Apple SDK."""
import os
from pathlib import Path
import re
import runpy
import shutil
import signal
import subprocess
import tempfile
import time
import unittest


TOOLS = Path(__file__).resolve().parents[1]
CORE = 'Tools/CoreChecks/core.sh'


class CoreChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for name in ('bin', 'tmp', 'home', 'sdk'):
            (self.root / name).mkdir()
        (self.root / 'sdk/SDKSettings.json').write_text('27.3')
        # Stand in for swiftc, and for macOS's lockf where there's only flock.
        self.tool('xcrun', '''[[ $1 != --show-sdk-path ]] || { echo "$SDK_FOLDER"; exit; }
            [[ " $* " == *" -emit-object "* ]] || { echo "${TOOLCHAIN:-one}"; exit; }
            echo build >> "$BUILDS"; sleep 0.3; [[ -z ${FAIL:-} ]] || exit 17
            [[ -z ${SAVED:-} ]] || echo "// saved meanwhile" >> "$SAVED"
            while [[ $# -gt 0 ]]; do case "$1" in -o|-emit-module-path) touch "$2" ;; esac; shift; done''')
        if not shutil.which('lockf'):
            self.tool('lockf', 'shift 3; exec flock "$@"')
        self.suite = self.root / 'suite.sh'
        self.suite.write_text(f'''#!/bin/bash
            set -euo pipefail
            source {CORE} "$1"
            test -f "$CORE_BUILD/OpenlistCore.o"
            test -f "$CORE_BUILD/OpenlistCore.swiftmodule"
            mkdir -p "$MEDIA/Openlist/Media"
            echo "$OPENLIST_CHECK_SESSION"''')
        self.env = dict(os.environ, HOME=str(self.root / 'home'), TMPDIR=str(self.root / 'tmp'), BUILDS=str(self.root / 'builds'), SDK_FOLDER=str(self.root / 'sdk'),
                        PATH=f'{self.root / "bin"}{os.pathsep}{os.environ["PATH"]}')

    def tool(self, name, body):
        path = self.root / 'bin' / name
        path.write_text('#!/bin/bash\n' + body + '\n')
        path.chmod(0o755)

    def start(self, name, checkout=TOOLS.parent, **env):
        suite = subprocess.Popen(['bash', str(self.suite), name], cwd=checkout, env={**self.env, **env}, start_new_session=True,
                                 text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.stop, suite)
        return suite

    def stop(self, suite):
        """End one that outlived its test: with the stand-ins gone it would run the real compiler."""
        if suite.returncode is None:
            os.killpg(suite.pid, signal.SIGKILL)
            suite.communicate()

    def builds(self):
        return (self.root / 'builds').read_text().count('build')

    def test_two_workers_share_one_build_and_leave_no_media(self):
        suites = [self.start('capture-1'), self.start('editor-2')]
        output = [suite.communicate(timeout=300)[0].strip() for suite in suites]
        self.assertEqual(([suite.returncode for suite in suites], output), ([0, 0], ['capture-1', 'editor-2']))
        self.assertEqual(self.builds(), 1)
        self.assertEqual(list((self.root / 'home').rglob('Openlist-Review-*')), [])

    def test_a_later_run_reuses_the_build_until_an_input_changes(self):
        for run, (toolchain, builds) in enumerate((('one', 1), ('one', 1), ('two', 2), ('one', 2))):
            # check.sh's own folder for shared builds is a new one each run, so this build can't be in it.
            suite = self.start('capture-1', TOOLCHAIN=toolchain, OPENLIST_CHECK_BUILD=str(self.root / f'run-{run}'))
            suite.communicate(timeout=300)
            self.assertEqual((suite.returncode, self.builds()), (0, builds))

    def test_an_sdk_update_under_the_same_path_makes_a_new_build(self):
        for version, builds in (('27.3', 1), ('27.4', 2)):
            (self.root / 'sdk/SDKSettings.json').write_text(version)
            self.start('capture-1').communicate(timeout=300)
            self.assertEqual(self.builds(), builds)

    def test_an_edit_during_or_after_a_build_makes_a_new_one(self):
        checkout = self.root / 'checkout'
        for folder in ('Tools/CoreChecks', 'Tools/EditorChecks', 'openlist/Model', 'openlist/Services', 'openlist/Next', 'Shared'):
            shutil.copytree(TOOLS.parent / folder, checkout / folder)
        suite = self.start('capture-1', checkout, SAVED='openlist/Services/Store.swift')
        self.assertIn('Run this again', suite.communicate(timeout=300)[1])
        self.assertEqual((suite.returncode, list((self.root / 'tmp').rglob('*.swiftmodule'))), (1, []))
        suite = self.start('capture-2', checkout)
        suite.communicate(timeout=300)
        self.assertEqual((suite.returncode, self.builds()), (0, 2))
        # With the old build, every suite would check the old code and pass.
        for builds, path in enumerate(('openlist/Services/Store.swift', 'Tools/CoreChecks/build.sh'), 3):
            with (checkout / path).open('a') as file:
                file.write('\n')
            self.start(f'capture-{builds}', checkout).communicate(timeout=300)
            self.assertEqual(self.builds(), builds, path)

    def test_a_half_deleted_build_is_made_again(self):
        self.start('capture-1').communicate(timeout=300)
        for builds, half in enumerate(('o', 'swiftmodule'), 2):
            for file in (self.root / 'tmp').rglob(f'*.{half}'):
                file.unlink()
            suite = self.start(f'capture-{builds}')
            suite.communicate(timeout=300)
            self.assertEqual((suite.returncode, self.builds()), (0, builds), half)

    def test_clean_up_keeps_eight_builds_and_any_used_within_the_hour(self):
        self.start('capture-1').communicate(timeout=300)
        used, = (self.root / 'tmp/openlist-checks').glob('core-*')
        # An old build that a suite links again counts as used now.
        os.utime(used, (0, 0))
        self.start('capture-2').communicate(timeout=300)
        for minutes, kept in ((50, 12), (70, 8)):
            for number in range(10):
                old = used.with_name(f'core-{number}')
                old.mkdir(exist_ok=True)
                os.utime(old, (time.time() - minutes * 60,) * 2)
            self.start('capture-3', TOOLCHAIN=str(minutes)).communicate(timeout=300)
            left = list(used.parent.glob('core-*'))
            self.assertEqual((len(left), used in left), (kept, True), minutes)

    def test_a_wait_that_runs_out_says_what_to_do(self):
        self.tool('lockf', 'exit 75')
        suite = self.start('capture-1')
        self.assertIn('Run this again', suite.communicate(timeout=300)[1])
        self.assertEqual(suite.returncode, 75)

    def test_a_failed_build_stops_both_workers(self):
        suites = [self.start('capture-1', FAIL='1'), self.start('editor-2', FAIL='1')]
        for suite in suites:
            self.assertNotIn('Run this again', suite.communicate(timeout=300)[1])
        self.assertEqual([suite.returncode for suite in suites], [17, 17])

    def test_a_run_needs_a_plain_name(self):
        # An empty one would send the checks' cleanup to Application Support.
        for name in ('', '../x', 'a b'):
            suite = self.start(name)
            suite.communicate(timeout=300)
            self.assertNotEqual(suite.returncode, 0, name)
        self.assertFalse((self.root / 'builds').exists())

    def test_scope_follows_the_core_and_no_suite_compiles_it_again(self):
        scope = runpy.run_path(str(TOOLS / 'ci-scope.py'))
        core = re.findall(r'(?:openlist|Shared|Tools)/\S+\.swift', (TOOLS / 'CoreChecks/build.sh').read_text())
        suites = [s for s in scope['all_suites']() if CORE in (TOOLS / f'run-{s}-checks.sh').read_text()]
        self.assertGreater(len(suites), 20)
        for path in core:
            self.assertLessEqual(set(suites), set(scope['suites_naming']([path.replace('*', 'New')])), path)
        for suite in suites:
            for call in re.findall(r'^xcrun swiftc "\$\{CORE\[@\]\}".*(?:\n  .*)*', (TOOLS / f'run-{suite}-checks.sh').read_text(), re.M):
                self.assertEqual([path for path in core if path in call.split()], [], suite)


if __name__ == '__main__':
    unittest.main()
