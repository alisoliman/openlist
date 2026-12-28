"""Real Git repositories and worktrees, with stand-ins for the list of running processes."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


TOOLS = Path(__file__).resolve().parents[1]
DEV, IOS, RELEASE = (f'build/{name}/DerivedData' for name in ('dev', 'ios', 'release'))


class CleanBuildsTests(unittest.TestCase):
    def setUp(self):
        # The accent is for ps and lsof, which can print it as an escape.
        temp = tempfile.TemporaryDirectory(suffix='é')
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name).resolve()
        self.here = self.temp / 'openlist'
        self.other = self.temp / 'other'
        (self.here / 'Tools').mkdir(parents=True)
        shutil.copy(TOOLS / 'clean-builds.py', self.here / 'Tools')
        shutil.copy(TOOLS.parent / '.gitignore', self.here)
        self.git('init', '-q')
        self.git('add', '.')
        self.git('-c', 'user.name=Test', '-c', 'user.email=test@example.com',
                 'commit', '-qm', 'test', '--no-gpg-sign')
        self.git('worktree', 'add', '-q', '--detach', str(self.other))
        self.path = f'{self.temp}/bin:{os.environ["PATH"]}'
        (self.temp / 'bin').mkdir()
        for tool in ('ps', 'lsof'):
            stand_in = self.temp / 'bin' / tool
            stand_in.write_text(f'#!/bin/bash\ncat "{self.temp}/{tool}"\n')
            stand_in.chmod(0o755)
            (self.temp / tool).touch()

    def git(self, *args):
        subprocess.run(['git', *args], cwd=self.here, check=True)

    def put(self, folder, *names, size=1):
        for name in names:
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_bytes(os.urandom(size))

    def running(self, command, folder='/', program='/usr/bin/tool'):
        (self.temp / 'ps').write_text(f'    1 /sbin/launchd\n  101 {command}\n')
        (self.temp / 'lsof').write_text('p1\nclaunchd\nfcwd\nn/\nftxt\nn/sbin/launchd\n'
                                        f'p101\nctool\nfcwd\nn{folder}\nftxt\nn{program}\n')

    def clean(self, *args, root=None, code=0):
        result = subprocess.run([sys.executable, (root or self.here) / 'Tools/clean-builds.py', *args],
                                env=dict(os.environ, PATH=self.path), capture_output=True, text=True)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def assertLeft(self, folder, *names):
        left = [str(path.relative_to(folder)) for top in ('.build', 'build', 'dist')
                for path in sorted((folder / top).rglob('*')) if path.is_file()]
        self.assertCountEqual(left, names)

    def test_listing_covers_every_checkout_and_deletes_nothing(self):
        names = ['.build/debug/app', f'{DEV}/app', f'{IOS}/Build/app', f'{RELEASE}/app']
        self.put(self.here, *names, size=2_000_000)
        self.put(self.other, *names, size=2_000_000)
        for args in ([], ['--worktrees']):
            output = self.clean(*args)
            self.assertIn(f'{self.here} (this checkout)', output)
            self.assertIn(f'{self.other}\n', output)
            self.assertEqual(output.count(f' 2 MB  {IOS}\n'), 2)
            self.assertRegex(output, r'--delete frees 8 MB .* --worktrees 16 MB')
            self.assertLeft(self.here, *names)
            self.assertLeft(self.other, *names)

    def test_deletes_in_the_other_worktrees_only_when_told_to(self):
        names = ['.build/app', f'{DEV}/app', f'{IOS}/app', f'{RELEASE}/app']
        self.put(self.here, *names)
        self.put(self.other, *names)
        self.assertNotIn(str(self.other), self.clean('--delete'))
        self.assertLeft(self.here)
        self.assertLeft(self.other, *names)
        self.clean('--delete', '--worktrees')
        self.assertLeft(self.other)

    def test_keeps_what_people_put_beside_the_build_output(self):
        kept = ['build/ios/verify.sh', 'build/ios/shots/today.png', 'build/dev/build.log',
                'build/review/DerivedData/app', 'dist/Openlist.zip']
        self.put(self.here, f'{IOS}/app', *kept, size=2_000_000)
        self.assertRegex(self.clean('--delete'), ' 8 MB  the rest of build/ +kept')
        self.assertLeft(self.here, *kept)

    def test_never_touches_a_file_git_knows_or_would_report(self):
        self.put(self.here, f'{DEV}/app', f'{IOS}/app', f'{IOS}/tracked.txt')
        self.git('add', '-f', f'{IOS}/tracked.txt')
        self.put(self.other, f'{DEV}/app')
        (self.other / '.gitignore').write_text('')
        output = self.clean('--delete', '--worktrees')
        self.assertEqual(output.count('kept: git tracks'), 2)
        self.assertLeft(self.here, f'{IOS}/app', f'{IOS}/tracked.txt')
        self.assertLeft(self.other, f'{DEV}/app')

    def test_keeps_a_worktree_inside_a_build_folder(self):
        self.git('worktree', 'add', '-q', '--detach', str(self.here / '.build/fix'))
        self.assertIn('kept: git lists a worktree in it', self.clean('--delete'))
        self.assertTrue((self.here / '.build/fix/.gitignore').is_file())

    @mock.patch.dict(os.environ)
    def test_never_asks_gits_file_watcher(self):
        os.environ.pop('GIT_CONFIG_COUNT', None)  # Its settings would win over the one below.
        watcher, asked = self.temp / 'bin/watcher', self.temp / 'asked'
        watcher.write_text(f'#!/bin/bash\ntouch "{asked}"\nprintf "token\\0"\n')
        watcher.chmod(0o755)
        self.git('config', 'core.fsmonitor', str(watcher))
        self.git('status', '--short')
        asked.unlink()
        self.put(self.here, f'{DEV}/app')
        self.clean()
        self.assertFalse(asked.exists())

    def test_never_follows_a_link(self):
        shared = self.temp / 'shared'
        self.put(shared, 'dev/DerivedData/app')
        self.put(self.here, '.build/app')
        (self.here / '.build/debug').symlink_to(shared)
        (self.here / 'build/dev').mkdir(parents=True)
        (self.here / DEV).symlink_to(shared / 'dev/DerivedData')
        (self.other / 'build').symlink_to(shared)
        output = self.clean('--delete', '--worktrees')
        self.assertEqual(output.count('kept: it is a link'), 2)
        self.assertFalse((self.here / '.build').exists())
        self.assertTrue((self.here / DEV / 'app').is_file())
        self.assertTrue((self.other / DEV / 'app').is_file())

    def test_keeps_a_release(self):
        app = 'Build/Products/Release/Openlist.app/Contents'
        kept = [f'{RELEASE}/{app}/embedded.provisionprofile', f'{IOS}/Openlist.xcarchive/Info.plist',
                f'{DEV}/export/OpenlistiOS.ipa', '.build/Openlist.dmg']
        also_kept = [f'{IOS}/OpenlistiOS.app/embedded.mobileprovision', '.build/Openlist.pkg']
        self.put(self.here, *kept)
        self.put(self.other, f'{RELEASE}/{app}/MacOS/openlist', *also_kept)
        output = self.clean('--delete', '--worktrees')
        self.assertIn(f'kept: it holds {app}/embedded.provisionprofile', output)
        self.assertLeft(self.here, *kept)
        self.assertLeft(self.other, *also_kept)

    @unittest.skipIf(os.geteuid() == 0, 'root can read every folder')
    def test_keeps_what_it_cannot_read(self):
        closed = self.here / DEV / 'closed'
        closed.mkdir(parents=True)
        closed.chmod(0)
        self.addCleanup(closed.chmod, 0o755)
        self.assertIn('kept: it changed or could not be read', self.clean('--delete'))
        self.assertTrue(closed.is_dir())

    def test_keeps_a_checkout_that_is_in_use(self):
        without_private = str(self.here).removeprefix('/private')
        app = f'{DEV}/Openlist Dev.app/Contents/MacOS/openlist-dev'
        for command, *files in [
                (f'/usr/bin/xcodebuild -derivedDataPath {DEV} build', self.here),
                (f'/usr/bin/swift-frontend -frontend -c {without_private}/openlist/App.swift',),
                (f'swift build --package-path {self.here}',),
                # Letter case makes no difference in a path on a Mac.
                ('swift build', str(self.here).upper()),
                ('/bin/bash ./Tools/run-ios-checks.sh', self.here),
                # A sandboxed app that was started by a relative path.
                (app, '/Users/me/Library/Containers/openlist.dev/Data', self.here / app),
                ('OpenlistMCPChecks', '/', self.here / '.build/debug/OpenlistMCPChecks')]:
            with self.subTest(command=command):
                self.put(self.here, f'{DEV}/app')
                self.put(self.other, f'{DEV}/app')
                self.running(command, *files)
                self.assertIn('running', self.clean('--delete', '--worktrees'))
                self.assertLeft(self.here, f'{DEV}/app')
                self.assertLeft(self.other)

    def test_other_processes_do_not_count(self):
        for command, *files in [
                (f'/usr/bin/xcodebuild -project {self.here}-2/openlist.xcodeproj', f'{self.here}-2'),
                (f'{DEV}/app', self.here, f'{self.here}-2/{DEV}/app'),
                ('vim ../../Tools/build-dev.sh', self.here / 'build/ios'),
                ('/bin/bash -lc ./Tools/build-dev.sh && python3 Tools/clean-builds.py --delete', self.here)]:
            with self.subTest(command=command):
                self.put(self.here, f'{DEV}/app')
                self.running(command, *files)
                self.clean('--delete')
                self.assertLeft(self.here)

    def test_deletes_nothing_when_it_cannot_see_what_is_running(self):
        self.put(self.here, f'{DEV}/app')
        for failure in ('exit 1', 'echo no >&2'):
            (self.temp / 'bin/lsof').write_text(f'#!/bin/bash\n{failure}\n')
            self.assertIn("Can't tell what is running", self.clean('--delete', code=1))
        # A sandbox can refuse to start ps.
        (self.temp / 'bin/ps').unlink()
        (self.temp / 'bin/git').symlink_to(shutil.which('git'))
        self.path = str(self.temp / 'bin')
        self.assertIn("Can't tell what is running", self.clean('--delete', code=1))
        self.assertLeft(self.here, f'{DEV}/app')

    def test_a_copy_of_the_source_is_not_a_checkout(self):
        copy = self.here / 'build/review/source'
        shutil.copytree(self.here / 'Tools', copy / 'Tools')
        self.put(copy, f'{DEV}/app')
        self.assertIn('git does not list', self.clean('--delete', root=copy, code=1))
        self.assertLeft(copy, f'{DEV}/app')

    @unittest.skipUnless(shutil.which('ps') and shutil.which('lsof'), 'needs ps and lsof')
    def test_finds_a_real_build_by_the_folder_it_works_in(self):
        self.path = os.environ['PATH']
        self.put(self.here, f'{DEV}/app')
        self.put(self.other, f'{DEV}/app')
        build = self.temp / 'xcodebuild'
        build.write_text('#!/bin/bash\nread -r\n')
        build.chmod(0o755)
        with subprocess.Popen([build], cwd=self.here, stdin=subprocess.PIPE):
            self.assertIn('kept: xcodebuild is running there', self.clean('--delete', '--worktrees'))
        self.assertLeft(self.here, f'{DEV}/app')
        self.assertLeft(self.other)


if __name__ == '__main__':
    unittest.main()
