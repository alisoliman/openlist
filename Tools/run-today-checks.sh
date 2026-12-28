#!/bin/bash
# The Mac's Today and date panel through the app's own Workbench: the
# type box, the chip and toast words, busy dots, Today's run, a move and its
# Undo, the flag, the panel's keys and Today's progress. Like the
# widget-workbench suite, it builds the whole app target, apart from the MCP
# server's package and the app's entry point, whose stand-ins it shares.
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash Tools/WidgetWorkbenchChecks/run.sh today Tools/TodayChecks openlist Shared
