"""Use a disposable local Git origin and fake Xcode/Apple operations only."""
from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile


SCRIPT = Path(__file__).resolve().parents[1] / "prepare-ios-release.py"


class IOSReleaseTests(unittest.TestCase):
    def setUp(self):
        spec = importlib.util.spec_from_file_location("ios_release", SCRIPT)
        self.tool = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.tool)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.tool.ROOT = root / "repo"
        self.tool.ROOT.mkdir()
        self.tool.STORE = root / "Application Support"
        self.tool.CONFIG = root / "config.json"
        self.tool.CONFIG.write_text(json.dumps(dict(key_path=str(root / "fake.p8"),
                                                    key_id="test", issuer_id="test")))
        (root / "fake.p8").touch()
        self.git = self.tool.git
        self.git("init", "-q", "-b", "main")
        self.git("remote", "add", "origin", str(self.tool.ROOT))
        self.project = self.tool.ROOT / "openlist.xcodeproj"
        self.project.write_text("committed")
        self.git("add", "openlist.xcodeproj")
        self.commit()
        self.calls = []
        self.commands = []
        self.tool.run = self.fake_apple
        self.tool.signed_entitlements = self.fake_entitlements
        self.invalid = {}
        self.archive_build = "13"
        self.interrupt = None

    def fake_entitlements(self, bundle):
        suffix = {"OpenlistiOS.app": "", "OpenlistiOSWidget.appex": ".widget",
                  "OpenlistiOSShare.appex": ".share"}[bundle.name]
        result = {"application-identifier": f"Y5UE64R7TQ.solimanali.openlist.ios{suffix}",
                  "com.apple.developer.team-identifier": "Y5UE64R7TQ",
                  "com.apple.security.application-groups": ["group.solimanali.openlist"],
                  "get-task-allow": False, "beta-reports-active": True}
        if not suffix:
            result.update({"aps-environment": "production",
                           "com.apple.developer.icloud-container-environment": "Production",
                           "com.apple.developer.icloud-container-identifiers": ["iCloud.solimanali.openlist"],
                           "com.apple.developer.icloud-services": ["CloudKit"]})
        result.update(self.invalid.get(suffix, {}))
        return result

    def commit(self):
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.com",
                 "commit", "-qam", "test", "--allow-empty", "--no-gpg-sign")
        return self.git("rev-parse", "HEAD")

    def fake_apple(self, folder, stage, command, **env):
        self.calls.append(stage)
        self.commands.append(command)
        if stage == "archive":
            self.assertEqual(command[command.index("-project") + 1].read_text(), "committed")
            self.build_output = command[command.index("-derivedDataPath") + 1]
            (self.build_output / "Build").mkdir(parents=True, exist_ok=True)
            archive = command[command.index("-archivePath") + 1]
            self.archive = folder / archive.name
            app = archive / "Products/Applications/OpenlistiOS.app"
            app.mkdir(parents=True)
            (app / "Info.plist").write_bytes(plistlib.dumps({}))
            (archive / "Info.plist").write_bytes(plistlib.dumps(dict(ApplicationProperties=dict(
                CFBundleIdentifier="solimanali.openlist.ios", Team="Y5UE64R7TQ",
                CFBundleVersion=self.archive_build, CFBundleShortVersionString="1.7"))))
        elif stage == "export":
            self.assertFalse(self.build_output.exists())
            path = command[command.index("-exportPath") + 1]
            path.mkdir()
            self.ipa = folder / "export/OpenlistiOS.ipa"
            with zipfile.ZipFile(path / self.ipa.name, "w") as package:
                for name in ("", "Widget", "Share"):
                    plug = f"/PlugIns/OpenlistiOS{name}.appex" if name else ""
                    identity = "solimanali.openlist.ios" + ("." + name.lower() if name else "")
                    package.writestr(f"Payload/OpenlistiOS.app{plug}/Info.plist", plistlib.dumps(dict(
                        CFBundleIdentifier=identity, CFBundleVersion="13", CFBundleShortVersionString="1.7",
                        UIDeviceFamily=[1, 2], OpenlistICloudEnvironment="Production")))
                    package.writestr(f"Payload/OpenlistiOS.app{plug}/PrivacyInfo.xcprivacy",
                                     plistlib.dumps(dict(NSPrivacyAccessedAPITypes=[])))
        elif stage == "validate":
            self.assertIn("--validate-app", command)
            (folder / "validate.log").write_text("VERIFY SUCCEEDED with no errors")
        else:
            self.fail(f"unexpected operation {stage}")
        if stage == self.interrupt:
            raise SystemExit("interrupted")

    def run_tool(self, *args):
        mask = os.umask(0o077)
        try:
            with patch.object(sys, "argv", [str(SCRIPT), "1.7", "13", *args]), \
                    redirect_stderr(io.StringIO()), redirect_stdout(io.StringIO()) as output:
                self.tool.main()
                return output.getvalue()
        finally:
            os.umask(mask)

    def test_interrupted_export_and_validation_never_repeat_archive(self):
        self.project.write_text("uncommitted local changes")
        for stage in ("export", "validate"):
            self.interrupt = stage
            with self.assertRaisesRegex(SystemExit, "interrupted"):
                self.run_tool()
            with self.assertRaisesRegex(SystemExit, "No validated IPA"):
                self.run_tool("--check")
        self.interrupt = None
        self.run_tool()
        self.run_tool()
        self.assertEqual(self.calls, ["archive", "export", "export", "validate", "validate"])
        with zipfile.ZipFile(self.ipa, "a") as package:
            package.writestr("changed", b"after validation")
        with self.assertRaisesRegex(SystemExit, "Refusing reuse"):
            self.run_tool("--check")

    def test_xcode_export_resumes_without_changing_archive_or_validation_auth(self):
        self.interrupt = "export"
        with self.assertRaisesRegex(SystemExit, "interrupted"):
            self.run_tool()
        self.interrupt = None
        self.run_tool("--xcode-export")
        self.run_tool("--check")
        self.assertEqual(self.calls, ["archive", "export", "export", "validate"])
        archive, key_export, xcode_export, validate = self.commands
        for command in (archive, key_export):
            self.assertIn("-authenticationKeyPath", command)
        self.assertIn("-allowProvisioningUpdates", xcode_export)
        self.assertFalse(any(str(x).startswith("-authenticationKey") for x in xcode_export))
        self.assertIn("--api-key", validate)
        self.assertIn("--api-issuer", validate)

    def test_ipa_path_is_only_for_a_validated_current_main_and_never_builds(self):
        with self.assertRaises(SystemExit):
            self.run_tool("--ipa-path")
        self.assertEqual(self.calls, [])
        self.run_tool()
        self.assertEqual(self.run_tool("--ipa-path"), str(self.ipa) + "\n")
        with self.assertRaises(SystemExit):
            self.run_tool("--candidate", self.git("rev-parse", "HEAD"), "--ipa-path")
        self.ipa.write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "Refusing reuse"):
            self.run_tool("--ipa-path")
        self.assertEqual(self.calls, ["archive", "export", "validate"])

    def test_prebuild_reused_only_for_identical_merged_tree(self):
        self.run_tool("--candidate", self.git("rev-parse", "HEAD"))
        self.commit()
        self.run_tool("--check")
        self.project.write_text("changed main")
        self.commit()
        with self.assertRaises(SystemExit):
            self.run_tool("--check")
        with self.assertRaises(SystemExit):
            self.run_tool("--ipa-path")
        self.assertEqual(self.calls, ["archive", "export", "validate"])

    def test_removed_ipa_recovers_from_archive_without_rebuilding(self):
        self.run_tool()
        self.ipa.unlink()
        with self.assertRaisesRegex(SystemExit, "No validated IPA"):
            self.run_tool("--check")
        self.run_tool()
        self.assertEqual(self.calls, ["archive", "export", "validate", "export", "validate"])

    def test_changed_export_cannot_be_blessed_on_validation_retry(self):
        self.interrupt = "validate"
        with self.assertRaisesRegex(SystemExit, "interrupted"):
            self.run_tool()
        with zipfile.ZipFile(self.ipa, "a") as package:
            package.writestr("changed", b"before validation")
        self.interrupt = None
        with self.assertRaisesRegex(SystemExit, "Export changed"):
            self.run_tool()

    def test_incorrect_archive_is_never_saved_or_exported(self):
        self.archive_build = "12"
        with self.assertRaisesRegex(SystemExit, "Archive identity"):
            self.run_tool()
        self.assertFalse(self.archive.exists())
        self.assertEqual(self.calls, ["archive"])

    def test_build_output_goes_only_once_the_archive_is_stored(self):
        self.interrupt = "archive"
        with self.assertRaisesRegex(SystemExit, "interrupted"):
            self.run_tool()
        self.assertTrue((self.build_output / "Build").is_dir())
        self.interrupt = None
        self.archive_build = "12"
        with self.assertRaisesRegex(SystemExit, "Archive identity"):
            self.run_tool()
        self.assertTrue((self.build_output / "Build").is_dir())
        self.archive_build = "13"
        self.run_tool()
        self.assertFalse(self.build_output.exists())
        self.run_tool("--check")
        # A run killed between storing the archive and deleting leaves this for the next one.
        self.build_output.mkdir()
        self.ipa.unlink()
        self.run_tool()
        self.assertFalse(self.build_output.exists())
        self.assertEqual(self.calls, ["archive"] * 3 + ["export", "validate"] * 2)

    def test_reexport_requires_unchanged_source_and_contents(self):
        self.interrupt = "export"
        with self.assertRaisesRegex(SystemExit, "interrupted"):
            self.run_tool()
        self.interrupt = None
        receipt = self.archive / "OpenlistSource.json"
        original = receipt.read_text()
        changed = json.loads(original)
        changed["candidate"]["tree"] = "different source"
        receipt.write_text(json.dumps(changed))
        with self.assertRaisesRegex(SystemExit, "Refusing re-export"):
            self.run_tool()
        receipt.write_text(original)
        (self.archive / "Products/Applications/OpenlistiOS.app/Info.plist").write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "Refusing re-export"):
            self.run_tool()
        self.assertEqual(self.calls, ["archive", "export"])

    def test_rejects_misconfigured_distribution_entitlements_before_validation(self):
        for suffix, key, value in [
                ("", "aps-environment", "development"),
                ("", "com.apple.developer.icloud-container-environment", "Development"),
                ("", "com.apple.developer.icloud-container-identifiers", ["another-container"]),
                (".widget", "com.apple.security.application-groups", ["other"]),
                (".share", "com.apple.developer.team-identifier", "wrong"),
                (".share", "get-task-allow", True),
                (".widget", "aps-environment", "production")]:
            with self.subTest(key=key):
                self.invalid = {suffix: {key: value}}
                with self.assertRaisesRegex(SystemExit, "Invalid signed entitlements"):
                    self.run_tool()
                self.assertFalse(self.ipa.exists())
        self.assertNotIn("validate", self.calls)
