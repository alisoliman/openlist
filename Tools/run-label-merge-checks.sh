#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "label-merge-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/label-merge-checks" \
  openlist/Services/Navigator.swift Tools/LabelMergeChecks/main.swift
"$OUT/label-merge-checks" "$OUT/Labels.store" merge
"$OUT/label-merge-checks" "$OUT/Labels.store" reopen
