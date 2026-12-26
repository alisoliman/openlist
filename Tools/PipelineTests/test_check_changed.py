"""Run the real command in throwaway repositories whose suites only print their names."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1]

STAGES = ('committed', 'staged', 'unstaged')
KINDS = ('edited', 'added', 'moved-from', 'moved-to', 'deleted')
SUITES = [f'{stage}-{kind}' for stage in STAGES for kind in KINDS] + ['other', 'phone']
MAIN = 'refs/remotes/origin/main'

# Neither this machine's git settings nor those of a hook that runs these tests.
ENV = {key: value for key, value in os.environ.items() if not key.startswith(('GIT_', 'OPENLIST_'))}
ENV.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM='1')
for role in ('AUTHOR', 'COMMITTER'):
    ENV.update({f'GIT_{role}_NAME': 'Test', f'GIT_{role}_EMAIL': 'test@example.com'})


class CheckChangedTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        for name in ('check-changed.sh', 'ci-scope.py'):
            self.write(f'Tools/{name}', (TOOLS / name).read_text())
        self.write('Tools/check.sh', re.sub(r'SUITES=\([^)]*\)', f'SUITES=({" ".join(SUITES)})',
                                            (TOOLS / 'check.sh').read_text(), count=1))
        self.write('Tools/run-ios-checks.sh', 'PART1=(FirstUITests)\nPART2=(SecondUITests)\nPART4=(PadUITests)\n')
        self.write('Tools/iOS/shared-sources.txt', '')
        self.write('.gitignore', 'build/\n')
        self.write('README.md', '')
        for suite in SUITES:
            # Each suite reads the folder with its own name.
            folder = 'OpenlistiOS' if suite == 'phone' else f'openlist/{suite}'
            self.write(f'Tools/run-{suite}-checks.sh', f'#!/bin/bash\necho ran {suite} # {folder}/\n')
            self.write(f'{folder}/old.swift', 'old')
        self.git('init', '-q', '-b', 'main')
        self.commit()
        self.git('update-ref', MAIN, 'HEAD')
        self.git('checkout', '-q', '-b', 'change')

    def write(self, path, text):
        path = self.root / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        if path.suffix == '.sh':
            path.chmod(0o755)

    def git(self, *args):
        return subprocess.run(['git', *args], cwd=self.root, env=ENV, check=True,
                              stdout=subprocess.PIPE, text=True).stdout.strip()

    def commit(self):
        self.git('add', '-A')
        self.git('commit', '-qm', 'change')

    def changed(self, *args, **env):
        """The suites that ran, and the command's result."""
        result = subprocess.run(['./Tools/check-changed.sh', *args], cwd=self.root, env=ENV | env,
                                capture_output=True, text=True)
        return re.findall(r'^ran (.+)$', result.stdout, re.M), result

    def test_every_state_of_a_file_selects_the_suite_that_reads_it(self):
        for stage in STAGES:
            files = {kind: self.root / f'openlist/{stage}-{kind}' for kind in KINDS}
            (files['edited'] / 'old.swift').write_text('new')
            (files['added'] / 'a new file.swift').write_text('')
            (files['moved-from'] / 'old.swift').rename(files['moved-to'] / 'moved here.swift')
            (files['deleted'] / 'old.swift').unlink()
            if stage == 'committed':
                self.commit()
            elif stage == 'staged':
                self.git('add', '-A')
        ran, result = self.changed()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(ran, [suite for suite in SUITES if suite not in ('other', 'phone')])
        for stage in STAGES:
            self.assertIn(f'\n  openlist/{stage}-moved-from/old.swift\n', result.stdout)
            self.assertIn(f'\n  openlist/{stage}-moved-to/moved here.swift\n', result.stdout)

    def test_only_this_branchs_changes_count(self):
        self.git('checkout', '-q', 'main')
        self.write('openlist/other/old.swift', 'someone else')
        self.commit()
        self.git('update-ref', MAIN, 'HEAD')
        self.git('checkout', '-q', 'change')
        self.write('openlist/other/build/ignored.swift', '')
        ran, result = self.changed()
        self.assertEqual((ran, result.returncode), ([], 0), result.stderr)
        self.assertIn('Nothing has changed', result.stdout)

    def test_a_name_is_passed_on_whole(self):
        # Half a name is a file no suite reads, which would select them all.
        for name in ('two  spaces', 'line\nbreak', '"quotes" \'and\' \\', '-dash', 'é', '*'):
            self.write(f'openlist/other/{name}.swift', '')
        ran, result = self.changed()
        self.assertEqual(ran, ['other'], result.stdout + result.stderr)

    def test_a_list_too_long_for_one_call_selects_every_suite(self):
        # All documentation, which needs nothing, so any answer for a part of it runs nothing.
        count = min(os.sysconf('SC_ARG_MAX'), 6 << 20) // 1000 + 1
        self.write('bin/git', f'''#!/bin/bash
if [[ "$*" == *ls-files* ]]; then
    printf -v name 'docs/%01000d' 0
    yes "$name" | head -n {count} | tr '\\n' '\\0'
fi
''')
        (self.root / 'bin/git').chmod(0o755)
        ran, result = self.changed('--list', PATH=f'{self.root}/bin:' + ENV['PATH'])
        self.assertIn('ci-scope.py failed, so every suite is needed', result.stdout[-200:], result.stderr)

    def test_every_suite_when_git_cannot_compare(self):
        def commit(message, *parents):
            return self.git('commit-tree', 'HEAD^{tree}', '-m', message, *(arg for parent in parents for arg in ('-p', parent)))

        self.write('README.md', 'edited')
        ours, theirs = commit('ours', 'HEAD'), commit('theirs', 'HEAD')
        self.git('update-ref', 'HEAD', commit('ours and theirs', ours, theirs))
        for state, command in {
            'two merge bases': ('update-ref', MAIN, commit('theirs and ours', theirs, ours)),
            'no shared history': ('update-ref', MAIN, commit('another root')),
            'no origin/main': ('update-ref', '-d', MAIN),
            'only a local branch of that name': ('branch', 'origin/main'),
        }.items():
            with self.subTest(state):
                self.git(*command)
                self.assertIn('so every suite is needed.\nNot run here: a release build and the iOS tests',
                              self.changed('--list')[1].stdout)
        (self.root / '.git').rename(self.root / 'not-git')
        self.assertEqual(self.changed()[0], SUITES)

    def test_every_suite_when_the_scope_fails(self):
        for script in ('print("no answer")', 'raise SystemExit("broken rules")'):
            with self.subTest(script):
                self.write('Tools/ci-scope.py', script)
                ran, result = self.changed()
                self.assertEqual(ran, SUITES, result.stderr)
        self.assertIn('broken rules', result.stderr)

    def test_list_shows_the_choice_and_runs_nothing(self):
        self.write('openlist/other/old.swift', 'edited')
        self.write('OpenlistiOSUITests/SecondUITests.swift', 'final class SecondUITests: XCTestCase {}\n')
        self.write('OpenlistiOSUITests/PadUITests.swift', 'final class PadUITests: XCTestCase {}\n')
        ran, result = self.changed('--list')
        self.assertEqual((ran, result.returncode), ([], 0), result.stderr)
        self.assertIn('\n  openlist/other/old.swift\n', result.stdout)
        self.assertIn('\nSuites: other\n', result.stdout)
        self.assertIn('\nNot run here: a release build\n', result.stdout)
        self.assertIn('\nNot run here: iOS test parts 2/3 ipad (OPENLIST_IOS_PART=', result.stdout)
        # An argument it doesn't know must not start anything.
        ran, result = self.changed('--lsit')
        self.assertEqual((ran, result.returncode), ([], 2))

    def test_documentation_needs_no_suite_and_an_unknown_file_needs_all(self):
        self.write('README.md', 'edited')
        ran, result = self.changed()
        self.assertEqual((ran, result.returncode), ([], 0), result.stderr)
        self.assertIn('No Mac suite is needed', result.stdout)
        self.assertNotIn('Not run here', result.stdout)
        self.write('OpenlistiOS/old.swift', 'edited')
        ran, result = self.changed()
        self.assertEqual(ran, ['phone'])
        self.assertIn('\nNot run here: iOS test parts 1/3 2/3 3/3 ipad (', result.stdout)
        self.assertNotIn('a release build', result.stdout)
        self.write('notes.txt', 'no suite names this')
        self.assertEqual(self.changed()[0], SUITES)

    def test_a_failing_suite_fails_the_command(self):
        self.write('Tools/run-other-checks.sh', '#!/bin/bash\nexit 17\n')
        self.assertEqual(self.changed()[1].returncode, 17)


if __name__ == '__main__':
    unittest.main()
