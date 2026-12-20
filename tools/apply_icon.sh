#!/bin/sh
# Regenerate icon assets and apply one palette (A-F) to Settings, Sileo and prefs hero.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
KEY="${1:-A}"
python3 "$ROOT/tools/make_icons.py" >/dev/null
MASTER="$ROOT/tools/icon_masters/FadeTorchIcon_${KEY}.png"
test -f "$MASTER" || { echo "unknown icon key: $KEY"; exit 1; }
cp "$MASTER" "$ROOT/PrefsResources/FadeTorchHero.png"
cp "$MASTER" "$ROOT/icon.png"
python3 - "$MASTER" "$ROOT/layout/Library/PreferenceLoader/Preferences/FadeTorch.png" <<'PY'
from PIL import Image
import sys
Image.open(sys.argv[1]).resize((96, 96), Image.LANCZOS).save(sys.argv[2])
PY
echo "applied icon $KEY"
