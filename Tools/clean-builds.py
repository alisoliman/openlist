#!/usr/bin/env python3
"""Lists the build output in this checkout and its other worktrees, with sizes.

--delete removes it from this checkout. --delete --worktrees removes it from the others
too. Leave that to their owner, because whoever works there has to build again.
Only .build and the DerivedData folders of the scripts in Tools can go. The rest of
build/ stays, because people keep scripts, pictures and notes there. So does dist/,
which holds releases.
"""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess


ROOT = Path(__file__).resolve().parents[1]
FOLDERS = ['.build', 'build/dev/DerivedData', 'build/ios/DerivedData', 'build/release/DerivedData', 'build/release-check/DerivedData']
# A release's archive or package, or the profile inside an app that a team signed.
RELEASE = re.compile(r'\.(xcarchive|ipa|dmg|pkg)$|^embedded\.(mobileprovision|provisionprofile)$')
# The scripts count as well. No build runs while run-ios-checks.sh waits for its
# simulator, but it still needs what it has just built.
BUILDING = re.compile(r'(?:^|/)(xcodebuild|swift[\w-]*|bash (?!-)(?:.*/)?Tools/[\w-]+\.sh)(?: |$)')


def run(*command):
    # In a plain C locale, ps and lsof print the accents in a path as escapes.
    return subprocess.run(command, capture_output=True, encoding='utf-8', errors='replace',
                          env={**os.environ, 'LC_ALL': 'C.UTF-8'})


def processes(*command):
    try:
        result = run(*command)
        problem = result.stderr.strip() or result.returncode
    except OSError as error:
        problem = error
    if problem:
        raise SystemExit(f"Can't tell what is running, so nothing more was deleted. {command[0]}: {problem}")
    return result.stdout


def in_use(checkout):
    """What is building in a checkout or running from it, if anything is."""
    # Tools often drop the /private from a path under /private/tmp, and git keeps a path
    # in the letter case that someone typed.
    path = '(?i:(/private)?' + re.escape(str(checkout).removeprefix('/private')) + ')'
    tools = {}
    commands = processes('ps', '-A', '-ww', '-o', 'pid=', '-o', 'command=')
    for pid, command in re.findall(r'^ *(\d+) +(.*)$', commands, re.M):
        tool = BUILDING.search(command)
        if tool:
            tools[pid] = tool[1]
            if re.search(path + r'(?![\w.-])', command):
                return f'{tool[1]} is running there (process {pid})'
    # A command line often holds relative paths. So look at the folder a build works in
    # (cwd) and at the file a program was started from (txt). The folder an app works in
    # says nothing, because a sandboxed app moves to its container.
    listed = processes('lsof', '-w', '-d', 'cwd,txt', '-Fpcfn')
    for pid, name, files in re.findall(r'^p(\d+)\nc(.*)\n((?:[fn].*\n)+)', listed, re.M):
        if (re.search('^ftxt\nn' + path + r'/\.?build/', files, re.M)
                or pid in tools and re.search('^n' + path + '(/|$)', files, re.M)):
            return f'{tools.get(pid, name)} is running there (process {pid})'
    return None


def measure(top, skipping=()):
    """A folder's size on disk, and why it should stay if something in it says so."""
    size, reason = 0, None

    def failed(error):
        nonlocal reason
        reason = f'it changed or could not be read: {error}'

    for parent, folders, files in os.walk(top, onerror=failed):
        folders[:] = [name for name in folders if os.path.join(parent, name) not in skipping]
        for name in folders + files:
            path = os.path.join(parent, name)
            try:
                size += os.lstat(path).st_blocks * 512
            except OSError as error:
                failed(error)
            if RELEASE.search(name):
                reason = f'it holds {os.path.relpath(path, top)}'
    return size, reason


def inspect(folder, checkout, checkouts):
    """A folder's size, and why it has to stay if it does."""
    if os.path.realpath(folder) != str(folder):
        return 0, 'it is a link, or behind one'
    size, reason = measure(folder)
    if any(folder in other.parents for other in checkouts):
        reason = 'git lists a worktree in it'
    # Succeeds only for an ignored folder with no tracked file in it. Without the setting,
    # git can start its file watcher, or wait for ever for one that is stuck.
    if not reason and run('git', '-c', 'core.fsmonitor=false', '-C', str(checkout),
                          'check-ignore', '-q', '--', str(folder)).returncode:
        reason = "git tracks a file in it, or doesn't ignore it"
    return size, reason or in_use(checkout)


def clean(checkout, checkouts, delete):
    """Lists a checkout's build output, deletes it if asked and returns the size of what can go."""
    folders = [checkout / name for name in FOLDERS]
    build = checkout / 'build'
    rest = freed = 0
    if build.is_dir() and not build.is_symlink():
        rest = measure(build, [str(folder) for folder in folders])[0]
    folders = [folder for folder in folders if os.path.lexists(folder)]
    if folders or rest:
        print(f'{checkout}{" (this checkout)" if checkout == ROOT else ""}', flush=True)
    for folder in folders:
        size, reason = inspect(folder, checkout, checkouts)
        if not reason:
            freed += size
            if delete:
                try:
                    shutil.rmtree(folder)
                except OSError as error:
                    raise SystemExit(f'Could not delete all of {folder}: {error}')
        note = f'kept: {reason}' if reason else 'deleted' if delete else ''
        print(f'{size / 1e6:9,.0f} MB  {str(folder.relative_to(checkout)):25}  {note}'.rstrip(), flush=True)
    if rest:
        print(f'{rest / 1e6:9,.0f} MB  {"the rest of build/":25}  kept: logs, and what people put there', flush=True)
    return freed


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--delete', action='store_true', help='delete what it lists in this checkout')
    parser.add_argument('--worktrees', action='store_true', help='with --delete, in the other worktrees too')
    args = parser.parse_args()

    listed = run('git', '-C', str(ROOT), 'worktree', 'list', '--porcelain')
    checkouts = [Path(line[len('worktree '):]).resolve() for line in listed.stdout.splitlines()
                 if line.startswith('worktree ')]
    if ROOT not in checkouts:
        raise SystemExit(f'git does not list {ROOT} as a checkout. {listed.stderr}')
    checkouts.sort(key=lambda checkout: checkout != ROOT)
    chosen = [ROOT] if args.delete and not args.worktrees else checkouts
    sizes = [clean(checkout, checkouts, args.delete) for checkout in chosen]
    if args.delete:
        print(f'Deleted {sum(sizes) / 1e6:,.0f} MB.')
    else:
        print(f'Nothing was deleted. --delete frees {sizes[0] / 1e6:,.0f} MB in this checkout, '
              f'and --delete --worktrees {sum(sizes) / 1e6:,.0f} MB in all of them. '
              'Leave the others to their owner.')


if __name__ == '__main__':
    main()
