"""Files that must not start a Mac, or not every Mac, and package updates that are only half done."""
import importlib.util
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('ci_scope', ROOT / 'Tools/ci-scope.py')
scope = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scope)


class ScopeTests(unittest.TestCase):
    def plan(self, *files):
        plan, _ = scope.scope(files)
        return plan['check'], plan['suites'], plan['release'], json.loads(plan['parts']) if plan['ios'] == 'true' else []

    def test_what_each_kind_of_file_starts(self):
        for files, plan in {
            ('README.md', '.github/dependabot.yml', '.github/ISSUE_TEMPLATE/config.yml', '.github/workflows/retry.yml'): ('none', '', 'false', []),
            ('Tools/ci-scope.py', 'Tools/ci_reuse.py', 'docs/DEVELOPMENT.md'): ('none', '', 'false', []),
            ('Tools/prepare-ios-release.py', 'Tools/clean-builds.py'): ('none', '', 'false', []),
            ('Tools/ci-scope.py', 'openlist/Next/NextShell.swift'): ('full', '', 'true', [1, 2, 3, 4]),
            ('Tools/check.sh', 'Tools/run-check-suites.py'): ('full', '', 'true', []),
            ('Tools/check-changed.sh',): ('none', '', 'false', []),
            ('Package.swift', 'Package.resolved', scope.XCODE_PINS): ('full', 'mcp mcp-helper', 'true', []),
            ('Tools/update-mcp-notices.sh',): ('full', 'mcp', 'true', []),
            ('.github/workflows/ci.yml',): ('full', '', 'true', [1, 2, 3, 4]),
            ('.github/workflows/release.yml', '.github/actions/setup/action.yml'): ('full', '', 'true', []),
            ('Config/New.entitlements',): ('full', '', 'true', [1, 2, 3, 4]),
            ('Config/Openlist-Info.plist', 'Config/OpenlistDev-Info.plist'): ('full', 'drag-payload local-links', 'true', [1, 2, 3, 4]),
            ('New/File.swift', 'MCPTransport/New.swift'): ('full', '', 'true', []),
            ('OpenlistiOSTests/New.swift',): ('none', '', 'false', [1]),
            ('OpenlistiOSUITests/TodayScheduleUITests.swift',): ('none', '', 'false', [3]),
            ('OpenlistiOSUITests/ScreensUITests.swift',): ('none', '', 'false', [1, 2, 3, 4]),
            ('Tools/ios-simulator.sh', 'Tools/ios-test-run.py'): ('none', '', 'false', [1, 2, 3, 4]),
            ('Shared/New.swift', 'New/File.swift'): ('full', '', 'true', [1, 2, 3, 4]),
            ('openlist.xcodeproj/project.pbxproj',): ('full', '', 'true', [1, 2, 3, 4]),
        }.items():
            with self.subTest(files=files):
                self.assertEqual(self.plan(*files), plan)

    def test_the_bundled_licences_select_the_suite_that_checks_them(self):
        self.assertIn('mcp', self.plan('openlist/ThirdPartyNotices.txt')[1].split())

    def test_xcode_pins_what_the_package_pins(self):
        # Dependabot updates only the first. Every iOS build and the next release then fail.
        root, xcode = ({pin['identity']: pin for pin in json.loads((ROOT / path).read_text())['pins']}
                       for path in ('Package.resolved', scope.XCODE_PINS))
        self.assertTrue(root)
        self.assertEqual(xcode, root, f'Copy the changed pins from Package.resolved to {scope.XCODE_PINS}')

    def test_the_package_asks_for_what_it_pins(self):
        # Only the iOS builds insist on the pins, and a change to the packages starts none.
        package = (ROOT / 'Package.swift').read_text()
        asked = dict(re.findall(r'\.package\(url: "[^"]*/([\w-]+)\.git", exact: "([^"]+)"\)', package))
        self.assertEqual(len(asked), package.count('.package('), 'Ask for each package by its exact version')
        pins = {pin['identity']: pin['state'].get('version') for pin in json.loads((ROOT / 'Package.resolved').read_text())['pins']}
        self.assertEqual(asked, {name: pins.get(name) for name in asked}, 'Update Package.resolved for Package.swift')

    def test_only_the_mac_app_links_a_package(self):
        project = (ROOT / 'openlist.xcodeproj/project.pbxproj').read_text()
        targets = dict(re.findall(r'\n\t\t\tname = "?([\w-]+)"?;\n\t\t\tpackageProductDependencies = \((.*?)\);', project, re.S))
        self.assertIn('OpenlistiOS', targets)
        self.assertEqual([name for name, products in targets.items() if products.strip()], ['openlist'])
