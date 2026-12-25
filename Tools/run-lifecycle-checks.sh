#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "lifecycle-check-$FIXTURE_ID"
xcrun swiftc "${CORE[@]}" -o "$OUT/lifecycle-checks" \
  openlist/Services/Store+Sidebar.swift Tools/LifecycleChecks/main.swift
trap '"$OUT/lifecycle-checks" "$OUT/Lifecycle.store" "$FIXTURE_ID" cleanup >/dev/null 2>&1 || true; rm -rf "$OUT"' EXIT
"$OUT/lifecycle-checks" "$OUT/Lifecycle.store" "$FIXTURE_ID" prepare
"$OUT/lifecycle-checks" "$OUT/Lifecycle.store" "$FIXTURE_ID" reopen
"$OUT/lifecycle-checks" "$OUT/Lifecycle.store" "$FIXTURE_ID" verify-reset
