#!/usr/bin/env python3
"""Runs xcodebuild's tests for run-ios-checks.sh, and ends a run that gets nowhere.

    ios-test-run.py xcodebuild -xctestrun ... test-without-building

xcodebuild can wait 40 minutes or longer for a simulator that never starts a test. This ends it if
no test starts in time, or if nothing is printed for a long time after one has. The exit status is
xcodebuild's, or 124 if it was ended before any test had started. Only such a run can be repeated
without hiding what a test found.
"""
import contextlib
import os
import re
import signal
import subprocess
import sys
import threading
import time

# In seconds. The first test usually starts within seconds, but on a Mac that was swapping it once
# took more than nine minutes. CI's Macs are slower, and the caller's simulator may have to boot.
START_LIMIT = float(os.environ.get('OPENLIST_IOS_START_LIMIT')
                    or (1200 if os.environ.get('GITHUB_ACTIONS') == 'true' or os.environ.get('OPENLIST_IOS_UDID') else 900))
GRACE = 60  # For xcodebuild to end by itself, before it is killed.
# XCTest announces each UI test, Swift Testing the unit tests as a whole.
STARTED = re.compile(rb"Test Case '.*' started|Test run started")


def log(output):
    # After Ctrl-C nothing reads this any more, and xcodebuild still has to finish.
    with contextlib.suppress(OSError):
        os.write(1, output)


def main(command):
    # A test can be silent for as long as it may take, and then its runner has to start again.
    silence = START_LIMIT + float(command[command.index('-maximum-test-execution-time-allowance') + 1])
    started = stopped = False
    reason = kill_at = None
    signals = []

    def stop(number, _):
        """Ctrl-C, or the disk check in ios-simulator.sh. xcodebuild may not have started yet."""
        nonlocal stopped
        stopped = True
        signals.append(number)

    def pass_on():
        nonlocal started, latest
        for line in process.stdout:
            latest = time.monotonic()
            started = started or STARTED.search(line) is not None
            log(line)
        process.wait()  # The loop below sleeps until this is done, or for half a second.

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    begun = latest = time.monotonic()
    reader = threading.Thread(target=pass_on, daemon=True)
    reader.start()
    while process.poll() is None:
        now = time.monotonic()
        if not kill_at:
            if started and now > latest + silence:
                reason = f'Nothing was printed for {silence:g} seconds'
            elif not started and now > begun + START_LIMIT:
                reason = f'No test started in {START_LIMIT:g} seconds'
            if reason:
                log(f'{reason}, so xcodebuild was stopped.\n'.encode())
                signals.append(signal.SIGINT)
        elif now > kill_at:
            process.kill()
        while signals:
            process.send_signal(signals.pop(0))
            kill_at = kill_at or now + GRACE
        reader.join(0.5)
    reader.join(GRACE)  # Something that xcodebuild started may still have its output open.
    if reason and not started and not stopped:
        return 124
    # A run that was stopped hasn't passed, whatever xcodebuild says.
    status = process.returncode or int(stopped or reason is not None)
    return status if status >= 0 else 128 - status


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
