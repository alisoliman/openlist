#!/usr/bin/env python3
"""Resume a signed Openlist iOS archive, export and Apple validation. Never uploads."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
STORE = Path.home() / "Library/Application Support/OpenlistRelease"
CONFIG = Path.home() / ".config/openlist/release/config.json"
BUNDLE = "solimanali.openlist.ios"
EXPORT = dict(destination="export", method="app-store-connect", signingStyle="automatic",
              teamID="Y5UE64R7TQ", iCloudContainerEnvironment="Production", stripSwiftSymbols=True,
              manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=False)


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def latest_main():
    git("fetch", "--no-tags", "origin", "+refs/heads/main:refs/remotes/origin/main")
    return git("rev-parse", "origin/main^{commit}")


def run(folder, stage, command, **env):
    log = folder / f"{stage}.log"
    print(f"{stage} → {log}", flush=True)
    with log.open("w") as stream:
        result = subprocess.run(command, cwd=folder, stdout=stream, stderr=subprocess.STDOUT,
                                env={**os.environ, **env})
    if result.returncode:
        raise SystemExit(f"{stage} failed. See {log}")


def archive_receipt(archive, candidate):
    info = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    if (info["CFBundleIdentifier"] != BUNDLE or info["Team"] != EXPORT["teamID"]
            or info["CFBundleShortVersionString"] != candidate["version"]
            or info["CFBundleVersion"] != candidate["build"]):
        raise SystemExit("Archive identity, team or version does not match the candidate.")
    app = archive / "Products/Applications/OpenlistiOS.app"
    if not (app / "Info.plist").is_file():
        raise SystemExit("Archive has no Openlist app.")
    files = {str(f.relative_to(app)): hashlib.sha256(f.read_bytes()).hexdigest()
             for f in sorted(app.rglob("*")) if f.is_file()}
    return dict(candidate=candidate, app_sha256=hashlib.sha256(json.dumps(files).encode()).hexdigest())


def signed_entitlements(bundle):
    subprocess.run(["codesign", "--verify", "--strict", "--deep", bundle], check=True)
    return plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", bundle]))


def verify_ipa(ipa, version, build):
    team = EXPORT["teamID"]
    cloud = {"aps-environment": "production",
             "com.apple.developer.icloud-container-environment": "Production",
             "com.apple.developer.icloud-container-identifiers": ["iCloud.solimanali.openlist"],
             "com.apple.developer.icloud-services": ["CloudKit"]}
    with tempfile.TemporaryDirectory() as temp:
        shutil.unpack_archive(ipa, temp, "zip")
        app = Path(temp) / "Payload/OpenlistiOS.app"
        bundles = {app: "", app / "PlugIns/OpenlistiOSShare.appex": ".share",
                   app / "PlugIns/OpenlistiOSWidget.appex": ".widget"}
        for folder, suffix in bundles.items():
            info = plistlib.loads((folder / "Info.plist").read_bytes())
            if (info["CFBundleIdentifier"] != BUNDLE + suffix or info["CFBundleVersion"] != build
                    or info["CFBundleShortVersionString"] != version or set(info["UIDeviceFamily"]) != {1, 2}
                    or (not suffix and info["OpenlistICloudEnvironment"] != "Production")):
                raise SystemExit(f"Unexpected identity, version or release settings in {folder}")
            privacy = plistlib.loads((folder / "PrivacyInfo.xcprivacy").read_bytes())
            if not isinstance(privacy.get("NSPrivacyAccessedAPITypes"), list):
                raise SystemExit(f"Invalid privacy manifest in {folder}")
            entitlements = signed_entitlements(folder)
            if (entitlements.get("application-identifier") != f"{team}.{BUNDLE}{suffix}"
                    or entitlements.get("com.apple.developer.team-identifier") != team
                    or entitlements.get("com.apple.security.application-groups") != ["group.solimanali.openlist"]
                    or entitlements.get("get-task-allow") is not False
                    or entitlements.get("beta-reports-active") is not True
                    or {k: entitlements[k] for k in cloud if k in entitlements} != ({} if suffix else cloud)):
                raise SystemExit(f"Invalid signed entitlements in {folder}")


def prepare(folder, candidate, commit, check_only, xcode_export=False):
    archive = folder / "Openlist.xcarchive"
    ipa = folder / "export/OpenlistiOS.ipa"
    receipt = folder / "validated.json"

    def digest(path=ipa):
        return hashlib.sha256(path.read_bytes()).hexdigest()

    if receipt.exists() and ipa.is_file():
        validated = json.loads(receipt.read_text())
        if validated["candidate"] != candidate or digest() != validated["sha256"]:
            raise SystemExit("The validated IPA or its source identity changed. Refusing reuse.")
        return ipa, validated["sha256"]
    if check_only:
        raise SystemExit("No validated IPA for current main. Run preparation first.")

    cfg = json.loads(CONFIG.read_text())
    key = Path(cfg["key_path"]).expanduser()
    if not key.is_file():
        raise SystemExit(f"Missing App Store Connect key at {key}")
    auth = ["-allowProvisioningUpdates", "-authenticationKeyPath", key,
            "-authenticationKeyID", cfg["key_id"], "-authenticationKeyIssuerID", cfg["issuer_id"]]

    # Publish a stage only after its command succeeds. A cancelled export or
    # validation can then continue from the last successful local output.
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        tmp = Path(temp)
        if not archive.exists() and not ipa.exists():
            if shutil.disk_usage(folder).free < 5 * 1024**3:
                print("Warning: less than 5 GiB free for Xcode.", flush=True)
            source = tmp / "source"
            source.mkdir()
            git("archive", "--format=tar", "-o", tmp / "source.tar", commit)
            subprocess.run(["tar", "-xf", tmp / "source.tar", "-C", source], check=True)
            run(folder, "archive", [
                "xcodebuild", "-project", source / "openlist.xcodeproj", "-scheme", "OpenlistiOS",
                "-configuration", "Release", "-destination", "generic/platform=iOS",
                "-archivePath", tmp / archive.name, "-derivedDataPath", folder / "DerivedData",
                "-onlyUsePackageVersionsFromResolvedFile", f"MARKETING_VERSION={candidate['version']}",
                f"CURRENT_PROJECT_VERSION={candidate['build']}", *auth, "archive"])
            staged = tmp / archive.name
            (staged / "OpenlistSource.json").write_text(json.dumps(archive_receipt(staged, candidate)))
            staged.rename(archive)
        # About 500 MB that only archiving reads. A failed archive keeps it for the next try.
        shutil.rmtree(folder / "DerivedData", ignore_errors=True)
        if not ipa.exists():
            source_receipt = archive / "OpenlistSource.json"
            if not source_receipt.is_file() or json.loads(source_receipt.read_text()) != archive_receipt(archive, candidate):
                raise SystemExit("Archive source or contents changed. Refusing re-export.")
            if ipa.parent.exists():
                # Preserve any logs from a cleaned-out export and recover from the archive.
                backup = Path(tempfile.mkdtemp(prefix="incomplete-", dir=folder))
                ipa.parent.rename(backup / "export")
            options = folder / "ExportOptions.plist"
            options.write_bytes(plistlib.dumps(EXPORT))
            # A team key may permit archiving and validation but lack cloud
            # distribution signing. Only change credentials on explicit request.
            export_auth = ["-allowProvisioningUpdates"] if xcode_export else auth
            run(folder, "export", ["xcodebuild", "-exportArchive", "-archivePath", archive,
                                   "-exportOptionsPlist", options, "-exportPath", tmp / "export", *export_auth])
            staged_ipa = tmp / "export" / ipa.name
            verify_ipa(staged_ipa, candidate["version"], candidate["build"])
            sha = digest(staged_ipa)
            (tmp / "export/candidate.json").write_text(json.dumps(dict(candidate=candidate, sha256=sha)))
            receipt.unlink(missing_ok=True)
            (tmp / "export").rename(ipa.parent)
        sha = digest()
        if json.loads((ipa.parent / "candidate.json").read_text()) != dict(candidate=candidate, sha256=sha):
            raise SystemExit("Export changed before validation. Refusing reuse.")
        run(folder, "validate", ["xcrun", "altool", "--validate-app", ipa,
                                 "--api-key", cfg["key_id"], "--api-issuer", cfg["issuer_id"]],
            API_PRIVATE_KEYS_DIR=str(key.parent))
        if digest() != sha or "VERIFY SUCCEEDED" not in (folder / "validate.log").read_text():
            raise SystemExit("Could not confirm Apple validation of this exact IPA.")
        (tmp / receipt.name).write_text(json.dumps(dict(candidate=candidate, sha256=sha, commit=commit)))
        (tmp / receipt.name).rename(receipt)
    return ipa, sha


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--xcode-export", action="store_true",
                        help="Use Xcode's signed-in account for export only, keeping the team key for archive and validation")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--candidate", help="Prebuild a reviewed local commit SHA before merge")
    mode.add_argument("--check", action="store_true", help="Verify current main and IPA only")
    mode.add_argument("--ipa-path", action="store_true",
                      help="Like --check, but print only the validated IPA path for altool")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", args.version) or not re.fullmatch(r"[1-9][0-9]*", args.build):
        parser.error("Expected a release version and positive build number")
    if args.candidate and not re.fullmatch(r"[0-9a-f]{7,40}", args.candidate):
        parser.error("Expected a reviewed commit SHA")
    os.umask(0o077)
    commit = git("rev-parse", args.candidate + "^{commit}") if args.candidate else latest_main()
    tree = git("rev-parse", commit + "^{tree}")
    folder = STORE / f"ios-{args.version}-build{args.build}-{tree}"
    check_only = args.check or args.ipa_path
    if check_only and not folder.is_dir():
        parser.error("No validated IPA for current main. Run preparation first.")
    folder.mkdir(parents=True, exist_ok=True)
    with (folder / ".lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit(f"Another process is preparing {folder}")
        ipa, sha = prepare(folder, dict(version=args.version, build=args.build, tree=tree), commit, check_only,
                           xcode_export=args.xcode_export)
    if args.ipa_path:
        print(ipa)
        return
    if args.candidate:
        print("Candidate only. Run --check against main after merge.")
    elif not args.check and git("rev-parse", latest_main() + "^{tree}") != tree:
        raise SystemExit("Main changed during preparation. Rerun to build the new source.")
    print(f"Source {commit} · tree {tree}\n{sha}  {ipa}")


if __name__ == "__main__":
    main()
