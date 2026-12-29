"""Exercise both notarytool phases offline, including ambiguous failures."""
from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "notarize-release.py"
SPEC = importlib.util.spec_from_file_location("notarize_release", SCRIPT)
notary = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(notary)
JOB = "21aaa255-dbc8-4b16-b33e-3f8010ee5cc9"
ABORT = (b"abortedUpload(resumeRequest: SotoS3.S3.ResumeMultipartUploadRequest("
         b"uploadRequest: PRIVATE, completedParts: []), error: HTTPClientError.connectTimeout)")


def reply(status=None, job=JOB):
    data = {"id": job}
    if status:
        data["status"] = status
    return subprocess.CompletedProcess([], 0, json.dumps(data).encode(), b"")


def error(stderr=ABORT, stdout=b""):
    return subprocess.CompletedProcess([], 1, stdout, stderr)


class NotarizationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.receipt = Path(temp.name) / "notarization.json"

    def submit(self, results, fail=False):
        output = io.StringIO()
        with patch.object(subprocess, "run", side_effect=results) as run:
            with redirect_stdout(output), redirect_stderr(output):
                args = ("signed.dmg", self.receipt, ["--keychain-profile", "profile"])
                if fail:
                    with self.assertRaises(SystemExit) as exc:
                        notary.notarize(*args)
                    self.assertNotIn("PRIVATE", str(exc.exception))
                else:
                    notary.notarize(*args)
        self.assertNotIn("PRIVATE", output.getvalue())
        self.assertEqual(run.call_count, len(results))
        for call in run.call_args_list:
            self.assertTrue(call.kwargs["capture_output"])
            self.assertEqual(call.args[0][:2], ["xcrun", "notarytool"])
            self.assertEqual(call.args[0][-4:], ["--keychain-profile", "profile", "--output-format", "json"])
        return [call.args[0][2:-4] for call in run.call_args_list]

    def test_only_the_failed_upload_is_retried_once(self):
        commands = self.submit([error(), reply(), reply("Accepted")])
        self.assertEqual(commands, [
            ["submit", "signed.dmg", "--no-wait"],
            ["submit", "signed.dmg", "--no-wait", "--no-s3-acceleration"],
            ["wait", JOB, "--timeout", "20m"],
        ])
        self.assertEqual(json.loads(self.receipt.read_text()), {"id": JOB, "status": "Accepted"})
        self.submit([error(), error()], fail=True)
        self.assertFalse(self.receipt.exists())

    def test_partial_unknown_or_identified_submissions_never_retry(self):
        for result in (
            error(b"HTTPClientError.connectTimeout"), error(b"401 PRIVATE"),
            error(ABORT.replace(b"[]", b"[part]")), error(ABORT + b"\nid: " + JOB.encode()),
            error(ABORT + b"\nstatus: In Progress"), error(stdout=reply("Accepted").stdout),
            error(stdout=b"{"), reply(job="PRIVATE"),
        ):
            with self.subTest(result=result):
                self.submit([result], fail=True)

    def test_wait_never_resubmits_and_requires_matching_accepted_id(self):
        other = "c6ae1108-5ddf-474f-adf3-4a8321ae68d2"
        for result in (error(), reply("In Progress"), reply("Invalid"), reply("Rejected"),
                       reply("PRIVATE"), reply(), reply("Accepted", other)):
            with self.subTest(result=result):
                commands = self.submit([reply(), result], fail=True)
                self.assertEqual(commands[-1], ["wait", JOB, "--timeout", "20m"])
                receipt = json.loads(self.receipt.read_text())
                self.assertEqual(receipt["id"], JOB)
                self.assertNotIn(receipt.get("status"), ["Accepted", "PRIVATE"])
