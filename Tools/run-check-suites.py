"""Run the check.sh selection on one Mac, in two independent groups or one by one."""
from concurrent.futures import ThreadPoolExecutor
import itertools
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time


# The four whole-app harnesses have their own containers and preferences.
# Keep their large Swift compilations and SwiftPM's nested build
# parallelism apart. They account for about half the full run.
LARGE = {'widget-workbench', 'today', 'next-pages', 'mac-workflow', 'mcp'}

# Either worker can take pure computations and suites with private fixtures
# once its own queue is empty. This also balances partially covered releases.
# New suites, window tests and the related migration fixtures stay serial
# with one another until their isolation has been checked.
# Workers take them in this order. The two long ones go first, or one could be
# left running alone at the end. ios-core only type-checks; mcp-helper has its
# own folder and lets the system pick its ports.
ISOLATED = ['ios-core', 'mcp-helper',
            'type-scale', 'scheduling', 'calendar-persistence', 'calendar-runtime',
            'calendar-layout', 'logic', 'block-selection', 'drag-payload', 'duplication',
            'reusable-copy', 'fragment', 'export', 'export-integration', 'lifecycle',
            'visibility', 'search', 'widget', 'inbox-navigation', 'sync', 'sync-conflict',
            'widget-snapshot', 'widget-action', 'signing']


def main(suites):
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

    def run_group(group):
        failed = []
        while True:
            with output:
                if stop.is_set() or not (group or shared):
                    return failed
                suite = (group or shared).pop(0)
                print(f'Running {suite} checks', flush=True)
            started = time.monotonic()
            # Keep each suite's diagnostics together, including compiler errors.
            with tempfile.TemporaryFile() as log:
                try:
                    result = subprocess.run([f'./Tools/run-{suite}-checks.sh'],
                                            stdout=log, stderr=subprocess.STDOUT)
                except OSError:
                    stop.set()
                    raise
                if result.returncode:
                    failed.append((suite, result.returncode))
                    if next(failures) >= limit:
                        # Let the other running suite finish and clean up its fixtures.
                        stop.set()
                with output:
                    elapsed = time.monotonic() - started
                    status = f'failed ({result.returncode})' if result.returncode else 'passed'
                    print(f'{suite} checks {status} in {elapsed:.1f}s', flush=True)
                    log.seek(0)
                    shutil.copyfileobj(log, sys.stdout.buffer)
                    sys.stdout.buffer.flush()

    if os.environ.get('OPENLIST_CHECK_JOBS') != '2':
        # One worker takes everything, in check.sh's order.
        large, small, shared = list(suites), [], []
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(run_group, large)
        second = pool.submit(run_group, small)
        try:
            failed = first.result() + second.result()
        finally:
            stop.set()
    if failed and keep_going:
        names, left = [suite for suite, _ in failed], [*large, *small, *shared]
        print(f'\nFailed: {" ".join(names)}')
        if left:
            print(f'Not run, after {len(names)} failures: {" ".join(left)}')
        print(f'Rerun {"both" if left else "what failed"}: ./Tools/check.sh {" ".join(names + left)}', flush=True)
    return failed[0][1] if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
