#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc "$@" -parse-as-library -wmo -swift-version 6 -default-isolation MainActor \
    -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -enable-upcoming-feature MemberImportVisibility -o "$OUT/chatgpt" \
    Shared/ReviewSession.swift openlist/ChatGPT/ChatGPT{API,Accounts,Authorization,Browser,Connection,Responses}.swift \
    openlist/ChatGPT/{TaskHandoff,HandoffFindings,HandoffPlan,HandoffAnswers,HandoffPlanner,HandoffJournal,HandoffWorkspace}.swift openlist/Services/{CodexTaskAgent,DotInbox,DotWebhook,DotHTTPS,DotEvents,DotMCPService,DotPickupTunnel,DotTunnelHealth}.swift \
    -D HANDOFF_TRANSPORT_CHECKS Tools/DotSetup/LocalQueue.swift Tools/ChatGPTChecks/*.swift
"$OUT/chatgpt"
