#!/bin/bash
# Fails when a view in openlist/Next or openlist/Views sets a font size with a
# number rather than a step of NXType: the Mac keeps one type scale.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Tools/TypeScaleChecks/main.py openlist/Next openlist/Views
