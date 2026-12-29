"""Run the check.sh selection in two independent groups on the same Mac."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import shutil
import subprocess
import sys
import tempfile
import threading
import time


# The five whole-app harnesses have their own containers and preferences.
# Keep their shared Swift compilation, SwiftPM's nested
# builds and the unsigned Xcode release build on the same worker.
LARGE = {'widget-workbench', 'today', 'next-pages', 'mac-workflow', 'handoff', 'mcp'}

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


def main(suites, build):
    stop = threading.Event()
    output = threading.Lock()
    large = [suite for suite in suites if suite in LARGE]
    small = [suite for suite in suites if suite not in LARGE and suite not in ISOLATED]
    shared = sorted((suite for suite in suites if suite in ISOLATED), key=ISOLATED.index)
    if build:
        # None is the build, never a suite name. It cannot be stolen by the
        # other worker, even when the selection has no other large tasks.
        large.insert(0, None)

    def run_group(group):
        while True:
            with output:
                if stop.is_set() or not (group or shared):
                    break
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
                except OSError:
                    stop.set()
                    raise
                if result.returncode:
                    # Let the other running suite finish and clean up its fixtures.
                    stop.set()
                with output:
                    elapsed = time.monotonic() - started
                    status = f'failed ({result.returncode})' if result.returncode else 'passed'
                    print(f'{label} {status} in {elapsed:.1f}s', flush=True)
                    log.seek(0)
                    shutil.copyfileobj(log, sys.stdout.buffer)
                    sys.stdout.buffer.flush()
                if result.returncode:
                    return result.returncode
        return 0

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(run_group, large)
        second = pool.submit(run_group, small)
        try:
            return first.result() or second.result()
        finally:
            stop.set()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', nargs=2, metavar=('VERSION', 'BUILD_NUMBER'))
    parser.add_argument('suites', nargs='+')
    args = parser.parse_args()
    sys.exit(main(args.suites, args.build))
