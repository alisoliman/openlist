#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "reusable-copy-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/copy-checks" \
  Tools/ReusableCopyChecks/main.swift
"$OUT/copy-checks" "$OUT/Copies.store" write
"$OUT/copy-checks" "$OUT/Copies.store" reopen
