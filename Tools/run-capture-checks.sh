#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "capture-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/capture-checks" \
  openlist/Next/NextFormat.swift Tools/CaptureChecks/main.swift
"$OUT/capture-checks"
