#!/usr/bin/env python3
"""Validate a focused UI test on Linux or list failing selectors from xcresulttool."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def device_part(selector):
    match = re.fullmatch(r'([A-Za-z][A-Za-z0-9_]*)/(test[A-Za-z0-9_]+)', selector)
    if not match:
        raise SystemExit('Specify one UI test as ClassName/testMethodName')
    cls, method = match.groups()
    runner = (ROOT / 'Tools/run-ios-checks.sh').read_text()

    def listed(group):
        return cls in re.search(rf'^{group}=\(([^)]*)\)', runner, re.M).group(1).split()

    path = ROOT / 'OpenlistiOSUITests' / f'{cls}.swift'
    source = path.read_text() if path.is_file() else ''
    if (listed('CAPTURE') or not re.search(rf'\bclass\s+{cls}\s*:\s*XCTestCase\b', source)
            or not re.search(rf'^\s*func\s+{method}\s*\(\s*\)', source, re.M)):
        raise SystemExit(f'Unknown or capture-only UI test: {selector}')
    # Part 1 supplies an iPhone. The requested method replaces the partition.
    return 4 if listed('PART4') else 1


def failed_ui_tests(results):
    def failed(node):
        if node.get('nodeType') == 'Test Case' and node.get('result') == 'Failed':
            yield node['nodeIdentifier'].split('(')[0]
        for child in node.get('children', []):
            yield from failed(child)

    for plan in results['testNodes']:
        for bundle in plan.get('children', []):
            if bundle.get('name') == 'OpenlistiOSUITests':
                yield from failed(bundle)


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--failed':
        for test in failed_ui_tests(json.loads(Path(sys.argv[2]).read_text())):
            print(f'Rerun this UI test with workflow_dispatch input ios_test={test}')
    elif len(sys.argv) == 2:
        print(device_part(sys.argv[1]))
    else:
        raise SystemExit('usage: ios-test-focus.py ClassName/testMethodName')
