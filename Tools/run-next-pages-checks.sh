#!/bin/bash
# The Mac's Inbox, ⌘K and Quick capture through the app's own
# Workbench: filing, snoozing and trashing a capture, File all, their Undo
# and Redo, a refused filing; ⌘K's sections, an empty match and Move to
# list…; and the page Quick capture attaches. Like the today suite, it
# builds the whole app target, apart from the MCP server's package and the
# app's entry point, whose stand-ins it shares.
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash Tools/WidgetWorkbenchChecks/run.sh next-pages Tools/NextPagesChecks openlist Shared
