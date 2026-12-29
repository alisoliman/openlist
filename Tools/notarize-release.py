#!/usr/bin/env python3
"""Submit one signed package, then wait for its exact Apple submission ID."""
import json
from pathlib import Path
import re
import subprocess
import sys
from uuid import UUID


def upload_aborted(result):
    # Only switch S3 endpoints when no parts reached Apple. A generic timeout
    # can occur after upload, when a second submission would duplicate the job.
    return (
        result.returncode > 0 and not result.stdout.strip()
        and b"abortedUpload(resumeRequest: SotoS3." in result.stderr
        and b"completedParts: []" in result.stderr
        and b"HTTPClientError.connectTimeout" in result.stderr
        and not re.search(rb'\b(?:id|submissionID|status)"?\s*[:=]', result.stderr, re.I)
    )


def response(result, action):
    # S3 error descriptions can include upload credentials. Never echo them.
    if result.returncode:
        raise SystemExit(f"notarytool {action} failed (exit {result.returncode})")
    try:
        data = json.loads(result.stdout)
        return str(UUID(data["id"])), data.get("status")
    except (ValueError, KeyError, TypeError, AttributeError):
        raise SystemExit(f"Invalid notarytool {action} response") from None


def notarize(package, receipt, credentials):
    def run(*args):
        return subprocess.run(["xcrun", "notarytool", *args, *credentials, "--output-format", "json"],
                              capture_output=True)

    receipt.unlink(missing_ok=True)
    upload = run("submit", package, "--no-wait")
    if upload_aborted(upload):
        print(f"Retrying {package} once without S3 acceleration", flush=True)
        upload = run("submit", package, "--no-wait", "--no-s3-acceleration")
    submission, _ = response(upload, "submit")
    # Keep the ID even if the wait times out. Apple continues processing it.
    receipt.write_text(json.dumps({"id": submission}) + "\n")
    print(f"Submitted {package} ({submission})", flush=True)
    job, status = response(run("wait", submission, "--timeout", "20m"), "wait")
    if job != submission:
        raise SystemExit(f"Unexpected notarization ID for {package}")
    if status not in ("Accepted", "Invalid", "Rejected", "In Progress"):
        raise SystemExit(f"Unknown notarization status for {submission}")
    receipt.write_text(json.dumps({"id": job, "status": status}) + "\n")
    if status != "Accepted":
        raise SystemExit(f"Notarization {submission} returned {status}")
    print(f"Apple accepted {package}")


if __name__ == "__main__":
    notarize(sys.argv[1], Path(sys.argv[2]), sys.argv[3:])
