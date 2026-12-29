#!/usr/bin/env python3
"""Check the tests that OPENLIST_IOS_TEST names, on Linux too, or name the failed ones from xcresulttool."""
import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUNNER = (ROOT / 'Tools/run-ios-checks.sh').read_text()


def device_part(name):
    """For a UI test class or ClassName/testMethodName. None if it is unknown or capture-only."""
    match = re.fullmatch(r'([A-Za-z][A-Za-z0-9_]*)(?:/(test[A-Za-z0-9_]+))?', name)
    if not match:
        return None
    cls, method = match.groups()

    def listed(group):
        return cls in re.search(rf'^{group}=\(([^)]*)\)', RUNNER, re.M).group(1).split()

    path = ROOT / 'OpenlistiOSUITests' / f'{cls}.swift'
    source = path.read_text() if path.is_file() else ''
    if (listed('CAPTURE') or not re.search(rf'\bclass\s+{cls}\s*:\s*XCTestCase\b', source)
            or method and not re.search(rf'^\s*func\s+{method}\s*\(\s*\)', source, re.M)):
        return None
    # Part 1 supplies an iPhone. The requested tests replace the partition.
    return 4 if listed('PART4') else 1


def steps(names):
    """What run-ios-checks.sh does with a list, in three lines: the part with its device and what runs by itself
    first, xcodebuild's arguments for the rest, and the bundles that need results."""
    names = list(dict.fromkeys(names.split()))
    parts = {name: device_part(name) for name in names if name != 'unit'}
    wrong = [name for name in parts if not parts[name]]
    if wrong or not names:
        raise SystemExit(f'Unknown or capture-only UI tests: {" ".join(wrong) or "none named"}. OPENLIST_IOS_TEST takes UI test '
                         'classes, ClassName/testMethodName and unit, for the unit tests, with spaces between them. '
                         'The file of a capture-only class says how to run it.')
    ipad = [name for name in parts if parts[name] == 4]
    iphone = [name for name in names if name not in ipad]
    if ipad and iphone not in ([], ['unit']):
        raise SystemExit(f'iPad and iPhone tests need a run each: one for {" ".join(ipad)}, another for {" ".join(iphone)}.')
    targets = {name: 'OpenlistiOSTests' if name == 'unit' else f'OpenlistiOSUITests/{name}' for name in names}
    bundles = sorted({target.split('/')[0] for target in targets.values()})
    # A test with no others to run after it needs no step of its own.
    first, restoration = [], re.search(r'^RESTORATION=OpenlistiOSUITests/(\S+)', RUNNER, re.M)[1]
    if 'unit' in names and len(names) > 1:
        first.append('units')
        names.remove('unit')
    if restoration.split('/')[0] in names or restoration in names and len(names) > 1:
        first.append('restoration')
        names = [name for name in names if name != restoration]
    lines = ['ipad' if ipad else '1/3', *first], [f'-only-testing:{targets[name]}' for name in names], bundles
    return '\n'.join(' '.join(line) for line in lines)


def write_ui_scheme(path):
    # build-for-testing still compiles every testable with -only-testing.
    # Keep the shared scheme's build dependencies and test environment intact.
    scheme = ET.parse(ROOT / 'openlist.xcodeproj/xcshareddata/xcschemes/OpenlistiOS.xcscheme')
    testables = scheme.find('TestAction/Testables')
    unit = testables.find('TestableReference/BuildableReference[@BlueprintName="OpenlistiOSTests"]/..')
    ui = testables.find('TestableReference/BuildableReference[@BlueprintName="OpenlistiOSUITests"]')
    if unit is None or ui is None:
        raise SystemExit('Expected both iOS test bundles in the shared OpenlistiOS scheme')
    testables.remove(unit)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('xb') as output:
        scheme.write(output, encoding='utf-8', xml_declaration=True)


def failed_tests(results):
    """As OPENLIST_IOS_TEST names them. A test that skipped itself fails the check too."""
    def failed(node):
        if node.get('nodeType') == 'Test Case' and node.get('result') not in ('Passed', 'Expected Failure'):
            yield node['nodeIdentifier'].split('(')[0]
        for child in node.get('children', []):
            yield from failed(child)

    for plan in results['testNodes']:
        for bundle in plan.get('children', []):
            if bundle.get('name') == 'OpenlistiOSUITests':
                yield from failed(bundle)
            elif bundle.get('name') == 'OpenlistiOSTests' and any(failed(bundle)):
                yield 'unit'


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--ui-scheme':
        write_ui_scheme(Path(sys.argv[2]))
    elif len(sys.argv) > 2 and sys.argv[1] == '--failed':
        failed = [test for file in sys.argv[2:] for test in failed_tests(json.loads(Path(file).read_text()))]
        if os.environ.get('GITHUB_ACTIONS') == 'true':
            for test in failed:
                if test != 'unit':
                    print(f'Rerun this UI test with workflow_dispatch input ios_test={test}')
        elif failed:
            print(f'To repeat only what failed: OPENLIST_IOS_TEST="{" ".join(failed)}" ./Tools/run-ios-checks.sh')
    elif len(sys.argv) == 3 and sys.argv[1] == '--list':
        print(steps(sys.argv[2]))
    elif len(sys.argv) == 2 and '/' in sys.argv[1] and device_part(sys.argv[1]):
        print(device_part(sys.argv[1]))
    else:
        raise SystemExit(f'Unknown or capture-only UI test: {" ".join(sys.argv[1:])}. Specify one as ClassName/testMethodName')
