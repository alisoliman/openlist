"""Run the check.sh selection on one Mac, in two independent groups or one by one."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import itertools
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time


# The four whole-app harnesses have their own containers and preferences.
# Keep their shared Swift compilation, SwiftPM's nested
# builds and the unsigned Xcode release build on the same worker.
LARGE = {'widget-workbench', 'today', 'next-pages', 'mac-workflow', 'mcp'}

# Either worker can take pure computations and suites with private fixtures
# once its own queue is empty. This also balances partially covered releases.
# New suites, window tests and the related migration fixtures stay serial
# with one another until their isolation has been checked.
# Start the two longest independent checks first. ios-core only type-checks.
# mcp-helper builds in its own directory and uses ephemeral loopback ports.
ISOLATED = ['ios-core', 'mcp-helper', 'type-scale', 'scheduling', 'calendar-persistence',
            'calendar-runtime', 'calendar-layout', 'logic', 'block-selection', 'drag-payload',
            'duplication', 'reusable-copy', 'fragment', 'export', 'export-integration',
            'lifecycle', 'visibility', 'search', 'widget', 'inbox-navigation', 'sync',
            'sync-conflict', 'widget-snapshot', 'widget-action', 'signing']


def report(failed, left, build):
    """Name what failed, what never ran and the command that reruns both."""
    def names(suites):
        return ', '.join(suite or 'Mac release build' for suite in suites)

    print(f'\nFailed: {names(failed)}')
    if left:
        print(f'Not run, after {len(failed)} failures: {names(left)}')
    again = failed + left
    suites = [suite for suite in again if suite]
    if suites:
        command = ['./Tools/check.sh', *(['--build', *build] if None in again else []), *suites]
    else:
        # Without a name, check.sh would run every suite.
        command = ['./Tools/build-release.sh', *build]
    print(f'Rerun {"both" if left else "what failed"}: {" ".join(command)}', flush=True)


def main(suites, build, jobs):
    stop = threading.Event()
    output = threading.Lock()
    # A compile error in shared code fails nearly every suite, so a run that keeps
    # going still stops once five have failed.
    keep_going = os.environ.get('OPENLIST_CHECK_KEEP_GOING') == '1'
    limit = 5 if keep_going else 1
    failures = itertools.count(1)  # across both workers
    large = [suite for suite in suites if suite in LARGE]
    small = [suite for suite in suites if suite not in LARGE and suite not in ISOLATED]
    shared = sorted((suite for suite in suites if suite in ISOLATED), key=ISOLATED.index)
    if build:
        # None is the build, never a suite name. It cannot be stolen by the
        # other worker, even when the selection has no other large tasks.
        large.insert(0, None)
    if jobs == 1:
        # One worker takes everything in check.sh's order, the build last.
        large, small, shared = ([*suites, None] if build else suites), [], []

    def run_group(group):
        failed = []
        while True:
            with output:
                if stop.is_set() or not (group or shared):
                    return failed
                suite = (group or shared).pop(0)
                if suite is None:
                    label = 'Mac release build'
                    command = ['./Tools/build-release.sh', *build]
                else:
                    label = f'{suite} checks'
                    command = [f'./Tools/run-{suite}-checks.sh']
                print(f'Running {label}', flush=True)
            started = time.monotonic()
            # Keep each suite's diagnostics together, including compiler errors.
            with tempfile.TemporaryFile() as log:
                try:
                    result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
                except OSError as error:
                    if not keep_going:
                        stop.set()
                        raise
                    # A script that can't start has failed like any other.
                    log.write(f'{error}\n'.encode())
                    result = subprocess.CompletedProcess(command, 126)
                if result.returncode:
                    failed.append((suite, result.returncode))
                    # Ctrl-C ends the suite too, and this worker can notice before the main thread.
                    if next(failures) >= limit or result.returncode == -signal.SIGINT:
                        # Let the other running suite finish and clean up its fixtures.
                        stop.set()
                with output:
                    elapsed = time.monotonic() - started
                    status = f'failed ({result.returncode})' if result.returncode else 'passed'
                    print(f'{label} {status} in {elapsed:.1f}s', flush=True)
                    log.seek(0)
                    shutil.copyfileobj(log, sys.stdout.buffer)
                    sys.stdout.buffer.flush()

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(run_group, large)
        second = pool.submit(run_group, small)
        try:
            failed = first.result()
            if keep_going or not failed:
                failed += second.result()
        finally:
            stop.set()
    if keep_going and failed:
        report([suite for suite, _ in failed], [*large, *small, *shared], build)
    return failed[0][1] if failed else 0


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', nargs=2, metavar=('VERSION', 'BUILD_NUMBER'))
    parser.add_argument('--jobs', type=int, choices=(1, 2), default=2)
    parser.add_argument('suites', nargs='+')
    args = parser.parse_args()
    sys.exit(main(args.suites, args.build, args.jobs))
