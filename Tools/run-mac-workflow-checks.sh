#!/bin/bash
# The Mac's Calendar, Focus, Activity, agent review, meeting notes,
# suggested steps and Settings through the app's own Workbench. Like the
# today suite, it builds the whole app target, apart from the MCP server's
# package and the app's entry point, whose stand-ins it shares.
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash Tools/WidgetWorkbenchChecks/run.sh mac-workflow Tools/MacWorkflowChecks openlist Shared
