#!/bin/bash
# Drives the widget command processor through the app's own Workbench, so a
# widget's tick, Start, Pause, Resume and Done are checked as the window takes
# them. It builds the whole app target, apart from the MCP server's package
# and the app's entry point.
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash Tools/WidgetWorkbenchChecks/run.sh widget-workbench Tools/WidgetWorkbenchChecks openlist Shared
