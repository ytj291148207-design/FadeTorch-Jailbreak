#!/bin/sh
# Regenerate the black FadeTorch icon (Sileo icon, Settings icon, settings hero).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 "$ROOT/tools/make_black_icon.py"
echo "black icon regenerated"
