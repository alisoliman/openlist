"""Package OpenAI's arm64 runtime-only client. No downloader ships in the app."""
import argparse
from hashlib import sha256
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
CACHE = HERE.parents[1] / "build/dot-runtime"
ENTITLEMENTS = HERE / "Runtime.entitlements"
# https://github.com/openai/tunnel-client/releases/tag/v0.0.23
VERSION = "0.0.23"
ARTIFACT = f"tunnel-client-runtime-v{VERSION}-darwin-arm64"
ARCHIVE = ARTIFACT + ".zip"
DIGEST = "5fb7d5e74b655c7223e7f42e8ed3eea2e3544be98bfff4b4dddcd3848df4f870"
CLIENT_DIGEST = "3391c5dd2afc927dc5af26d3bf99fcb686c14d8b03eb67fc3fef2a088a879965"
BINS = ("openlist-dot", "tunnel-client-runtime")
NOTICES = ("LICENSE", "NOTICE", ARTIFACT + "-licenses.txt")
DEPENDENCIES = HERE / "DependencyNotices.txt"


def require(condition, message):
    if not condition:
        raise SystemExit("Automatic pickup: " + message)


def package(*, download=False):
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / ARCHIVE
    if download and not path.is_file():
        with tempfile.TemporaryDirectory(dir=CACHE) as directory:
            target = Path(directory) / ARCHIVE
            for base in ("https://persistent.oaistatic.com/tunnel-client",
                         "https://github.com/openai/tunnel-client/releases/download"):
                result = subprocess.run([
                    "curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
                    "--proto-redir", "=https", "--max-time", "90", "--retry", "1", "--max-filesize", "9000000",
                    "-o", str(target), f"{base}/v{VERSION}/{ARCHIVE}",
                ])
                if result.returncode == 0:
                    require(sha256(target.read_bytes()).hexdigest() == DIGEST, "unexpected runtime archive")
                    target.replace(path)
                    break
    require(path.is_file() and not path.is_symlink() and sha256(path.read_bytes()).hexdigest() == DIGEST,
            "missing or invalid runtime archive")
    return ZipFile(path)


def install_runtime(helpers, archive):
    data = archive.read(BINS[1])
    require(sha256(data).hexdigest() == CLIENT_DIGEST, "unexpected runtime executable")
    binary = helpers / BINS[1]
    binary.unlink(missing_ok=True)
    binary.write_bytes(data)
    binary.chmod(0o755)


def embed(app):
    helpers = app / "Contents/Helpers"
    notices = app / "Contents/Resources/OpenAITunnel"
    for folder in (helpers, notices):
        folder.mkdir(parents=True, exist_ok=True)
        require(folder.resolve() == folder, "unexpected symlink in bundle")
    with package(download=True) as archive:
        install_runtime(helpers, archive)
        for name in NOTICES:
            target = notices / name
            target.unlink(missing_ok=True)
            target.write_bytes(archive.read(name))
    dependencies = notices / DEPENDENCIES.name
    dependencies.unlink(missing_ok=True)
    dependencies.write_bytes(DEPENDENCIES.read_bytes())
    guardian = helpers / BINS[0]
    guardian.unlink(missing_ok=True)
    subprocess.run(["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=27.0", "-Os", "-Wall", "-Werror",
                    str(HERE / "watch-runtime.c"), "-o", str(guardian)], check=True)


def sign(app, identity):
    if identity != "-":
        # Always sign the pinned executable. No downloads in the credentialed step.
        with package() as archive:
            install_runtime(app / "Contents/Helpers", archive)
    for name in BINS:
        subprocess.run(["codesign", "--force", "--timestamp=none" if identity == "-" else "--timestamp",
                        "--options", "runtime", "--sign", identity, "--identifier", "solimanali.openlist." + name,
                        "--entitlements", str(ENTITLEMENTS), str(app / "Contents/Helpers" / name)], check=True)


def verify(app, production):
    for name in BINS:
        binary = app / "Contents/Helpers" / name
        require(binary.is_file() and binary.resolve() == binary and os.access(binary, os.X_OK), "invalid " + name)
        require(subprocess.check_output(["lipo", "-archs", binary]).strip() == b"arm64", "unexpected architecture")
        subprocess.run(["codesign", "--verify", "--strict", binary], check=True)
        signed = subprocess.run(["codesign", "-dvv", "--entitlements", "-", "--xml", binary],
                                check=True, capture_output=True)
        details = signed.stderr.decode().splitlines()
        require("Identifier=solimanali.openlist." + name in details, "incorrect runtime identity")
        require(plistlib.loads(signed.stdout) == {"com.apple.security.app-sandbox": True,
                                                  "com.apple.security.inherit": True}, "unsafe runtime permissions")
        if production:
            require("TeamIdentifier=Y5UE64R7TQ" in details and any(
                line.startswith("Authority=Developer ID Application:") for line in details), "expected Developer ID")
    notices = app / "Contents/Resources/OpenAITunnel"
    dependencies = notices / DEPENDENCIES.name
    require(dependencies.resolve() == dependencies and dependencies.read_bytes() == DEPENDENCIES.read_bytes()
            and f"v{VERSION} " in dependencies.read_text().splitlines()[0], "missing or outdated dependency notices")
    with package() as archive:
        for name in NOTICES:
            path = notices / name
            require(path.resolve() == path and path.read_bytes() == archive.read(name), "missing notice " + name)
    print(f"Verified OpenAI tunnel runtime {VERSION}, process lifetime helper, sandbox and notices")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("embed", "verify", "sign"))
    parser.add_argument("bundle", type=Path)
    args = parser.parse_args()
    bundle = args.bundle.resolve(strict=True)
    require((bundle / "Contents/MacOS").is_dir(), "expected a Mac app")
    if args.mode == "embed":
        embed(bundle)
        sign(bundle, "-")
    elif args.mode == "sign":
        verify(bundle, False)
        sign(bundle, os.environ["SIGNING_IDENTITY"])
    verify(bundle, args.mode == "sign")
