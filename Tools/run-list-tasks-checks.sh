#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "list-tasks-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/list-tasks-checks" \
  Tools/ListTasksChecks/main.swift
"$OUT/list-tasks-checks"
