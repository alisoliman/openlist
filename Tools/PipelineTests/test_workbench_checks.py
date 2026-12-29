"""Check compilation sharing and fixture isolation without an Apple SDK."""
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest


TOOLS = Path(__file__).resolve().parents[1]
SUITES = ('widget-workbench', 'today', 'next-pages', 'mac-workflow')


class WorkbenchChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        tools = self.root / 'Tools'
        tools.mkdir()
        for name in ['check.sh', 'run-check-suites.py', *(f'run-{s}-checks.sh' for s in SUITES)]:
            shutil.copy2(TOOLS / name, tools)
        for directory in ('WidgetWorkbenchChecks', 'TodayChecks', 'NextPagesChecks', 'MacWorkflowChecks'):
            shutil.copytree(TOOLS / directory, tools / directory)
        for directory in ('openlist', 'Shared'):
            (self.root / directory).mkdir()
            (self.root / directory / 'Fixture.swift').touch()

        # Stand in for swiftc. Each tiny executable reports its actual environment
        # and arguments, just as the real Workbench sees them.
        compiler = self.root / 'xcrun'
        compiler.write_text(r'''#!/bin/bash
set -eu
test "$1" = swiftc
while [[ "$1" != -o ]]; do shift; done
out=$2
if [[ $out == *.o ]]; then
    echo "$out" >> builds
    touch "$out"
else
    cat > "$out" <<'SCRIPT'
#!/bin/bash
set -eu
test -d "$1"
printf '%s\t%s\t%s\t%s\n' "${0##*/}" "$1" "$2" "${OpenlistFixtureNow:-unset}" >> runs
if [[ ${FAIL:-} == "${0##*/}" ]]; then exit 17; fi
SCRIPT
    chmod +x "$out"
fi
''')
        compiler.chmod(0o755)
        # Minimal Linux images may lack macOS's uuidgen utility.
        if not shutil.which('uuidgen'):
            uuidgen = self.root / 'uuidgen'
            uuidgen.write_text('#!/bin/sh\ncat /proc/sys/kernel/random/uuid\n')
            uuidgen.chmod(0o755)
        self.env = dict(os.environ, PATH=f'{self.root}{os.pathsep}{os.environ["PATH"]}')
        self.env.pop('OPENLIST_CHECK_BUILD', None)
        self.env.pop('OpenlistFixtureNow', None)

    def invoke(self, *args, jobs='2', fail='', expected=0):
        env = dict(self.env, OPENLIST_CHECK_JOBS=jobs, FAIL=fail)
        result = subprocess.run(args, env=env, cwd=self.root, text=True, capture_output=True, timeout=60)
        self.assertEqual(result.returncode, expected, result.stderr + result.stdout)

    def test_only_compilation_is_shared_within_a_run(self):
        self.invoke('./Tools/check.sh', *SUITES)
        self.invoke('./Tools/check.sh', 'today', 'next-pages', 'mac-workflow',
                    jobs='1', fail='next-pages-checks', expected=17)
        self.invoke('./Tools/run-mac-workflow-checks.sh')
        builds = (self.root / 'builds').read_text().splitlines()
        self.assertEqual(len(builds), 3)
        self.assertEqual(len(set(builds)), 3)
        runs = (self.root / 'runs').read_text().splitlines()
        names, containers, preferences, clocks = zip(*(row.split('\t') for row in runs))
        self.assertEqual(names, tuple(f'{s}-checks' for s in (*SUITES, *SUITES[1:])))
        self.assertEqual(len(set(containers)), len(runs))
        self.assertEqual(len(set(preferences)), len(runs))
        self.assertEqual(clocks, ('2026-09-21T08:00:00',) + ('unset',) * (len(runs) - 1))
        for path in (*builds, *containers):
            self.assertFalse(Path(path).parent.exists(), path)

    def test_handoff_binary_can_have_its_own_launcher(self):
        output = self.root / 'handoff-checks'
        self.invoke('bash', 'Tools/WidgetWorkbenchChecks/run.sh', '--compile-only', str(output),
                    'handoff', 'Tools/MacWorkflowChecks', 'openlist', 'Shared')
        self.assertTrue(output.exists())
        self.assertFalse((self.root / 'runs').exists())
        self.assertEqual(len((self.root / 'builds').read_text().splitlines()), 1)

    def test_scope_sees_shared_sources_and_compiler(self):
        scope = runpy.run_path(str(TOOLS / 'ci-scope.py'))
        for path in ('openlist/New.swift', 'Shared/New.swift', 'Tools/WidgetWorkbenchChecks/run.sh',
                     'Tools/WidgetWorkbenchChecks/Support.swift'):
            self.assertTrue(set((*SUITES, 'handoff')).issubset(scope['suites_naming']([path])), path)
