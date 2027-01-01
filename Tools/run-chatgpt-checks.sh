#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The app itself needs neither interpreter. Exercise the setup tools on
# workstations that have the Sites toolchain.
if python3 -B -c 'import tomllib' >/dev/null 2>&1; then
    python3 -B Tools/ChatGPTChecks/pickup_setup.py
else
    echo "Pickup setup checks require Python 3.11+."
fi
if command -v node >/dev/null && node --experimental-transform-types -e '' >/dev/null 2>&1; then
    node --experimental-transform-types --test Tools/OpenlistPickup/site/checks/pickup.test.mjs
else
    echo "Pickup Site checks require Node with --experimental-transform-types."
fi
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc "$@" -parse-as-library -wmo -swift-version 6 -default-isolation MainActor \
    -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -enable-upcoming-feature MemberImportVisibility -o "$OUT/chatgpt" \
    Shared/ReviewSession.swift openlist/ChatGPT/ChatGPT{API,Accounts,Authorization,Browser,Connection,Responses}.swift \
    openlist/ChatGPT/{TaskHandoff,HandoffFindings,HandoffPlan,HandoffAnswers,HandoffPlanner,HandoffJournal,HandoffWorkspace}.swift openlist/Services/{CodexTaskAgent,DotInbox,MCPWebhook,MCPHTTPS,DotEvents,DotMCPService,DotSite}.swift \
    Tools/ChatGPTChecks/*.swift
"$OUT/chatgpt"
