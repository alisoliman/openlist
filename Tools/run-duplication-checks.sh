#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "duplication-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/duplication-checks" \
  Tools/DuplicationChecks/main.swift
"$OUT/duplication-checks"
