#!/usr/bin/env python3
"""Runs the taste skill's copy linter over the words the apps show.

    Tools/copy-lint.py            every app target
    Tools/copy-lint.py --list     also write each string with its file and line

Gathers the string literals the interface shows (Text, Button, Label, help,
accessibility labels, alerts, titles and the like) from the Mac, iPhone and
widget sources into one draft, then runs
.claude/skills/design-taste-frontend/scripts/copy-lint.mjs on it, which counts
the tells of model-written copy: slop words, stock phrases, chatbot residue,
exclamation marks, contrast frames, virtue words and default-cast names.
docs/design/TASTE.md says which of its findings apply to an app's words.

Needs Node 22 or later. A development tool; not part of check.sh, as the
linter's word lists move with the skill's updates.
"""

import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TARGETS = ["openlist", "OpenlistiOS", "OpenlistWidget", "OpenlistiOSWidget", "OpenlistiOSShare",
           "Shared", "SharediOS", "OpenlistMCPHelper"]
LINT = ROOT / ".claude/skills/design-taste-frontend/scripts/copy-lint.mjs"

# A call or argument whose string the interface shows.
SHOWN = re.compile(
    r'(Text|Button|Label|Toggle|Section|LabeledContent|navigationTitle|help|accessibilityLabel|'
    r'accessibilityHint|alert|confirmationDialog|Picker|Menu|TextField|ContentUnavailableView|prompt|'
    r'title|message|subtitle|placeholder|hint|detail|caption)\s*[:(]\s*"((?:[^"\\]|\\.)*)"')
# Symbol names, identifiers and keys, which no one reads.
IDENTIFIER = re.compile(r"[a-z0-9_.\-]+")


def strings():
    for target in TARGETS:
        for path in sorted((ROOT / target).rglob("*.swift")):
            if "Test" in path.name:
                continue
            source = path.read_text(encoding="utf-8")
            for match in SHOWN.finditer(source):
                text = match.group(2)
                if len(text) < 2 or not re.search(r"[A-Za-z]{2}", text) or IDENTIFIER.fullmatch(text):
                    continue
                line = source.count("\n", 0, match.start()) + 1
                # Interpolations read as their placeholder, "\(count) open" as "(count) open".
                yield path.relative_to(ROOT), line, text.replace("\\(", "(")


def main():
    if not LINT.exists():
        sys.exit(f"copy-lint: {LINT.relative_to(ROOT)} is missing; install the skill with "
                 "`npx skills experimental_install`")
    found = list(strings())
    with tempfile.TemporaryDirectory() as folder:
        draft = Path(folder) / "openlist-copy.md"
        draft.write_text("".join(f"{text}\n\n" for _, _, text in found), encoding="utf-8")
        if "--list" in sys.argv:
            listing = ROOT / "build/copy-lint/strings.tsv"
            listing.parent.mkdir(parents=True, exist_ok=True)
            listing.write_text("".join(f"{path}:{line}\t{text}\n" for path, line, text in found), encoding="utf-8")
            print(f"Wrote {len(found)} strings to {listing.relative_to(ROOT)}", flush=True)
        print(f"{len(found)} strings from {', '.join(TARGETS)}", flush=True)
        result = subprocess.run(["node", str(LINT), str(draft), "--kind", "software"], check=False)
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
