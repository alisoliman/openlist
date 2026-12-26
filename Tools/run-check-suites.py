"""Run the check.sh selection in two independent groups on the same Mac."""
from concurrent.futures import ThreadPoolExecutor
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
    large = [suite for suite in suites if suite in LARGE]
    small = [suite for suite in suites if suite not in LARGE and suite not in ISOLATED]
    shared = sorted((suite for suite in suites if suite in ISOLATED), key=ISOLATED.index)

    def run_group(group):
        while True:
            with output:
                if stop.is_set() or not (group or shared):
                    break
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
                    # Let the other running suite finish and clean up its fixtures.
                    stop.set()
                with output:
                    elapsed = time.monotonic() - started
                    status = f'failed ({result.returncode})' if result.returncode else 'passed'
                    print(f'{suite} checks {status} in {elapsed:.1f}s', flush=True)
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
    sys.exit(main(sys.argv[1:]))
