#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Tools/TypeScaleChecks/main.py openlist/Next openlist/Views openlist/Planning
