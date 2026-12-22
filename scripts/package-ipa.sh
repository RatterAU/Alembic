#!/bin/bash
# Packages a built Alembic.app as an unsigned IPA with no local paths in it.
# Usage: scripts/package-ipa.sh <path/to/Alembic.app> [out.ipa]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$1"; OUT="${2:-$ROOT/build/Alembic.ipa}"
mkdir -p "$(dirname "$OUT")"; OUT="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/Payload"; cp -R "$APP" "$WORK/Payload/Alembic.app"

# Python caches record the path they were compiled at.
find "$WORK/Payload" -type d -name __pycache__ -prune -exec rm -rf {} +

# FFmpeg and Mbed TLS keep their build paths. Overwrite with one of the same length.
python3 -I - "$WORK/Payload" "$ROOT" "$HOME" <<'PY'
import os, subprocess, sys
payload, *paths = sys.argv[1:]
paths = [p.encode() for p in paths]
changed = []
for folder, _, names in os.walk(payload):
    for name in names:
        path = os.path.join(folder, name)
        if os.path.islink(path):
            continue
        with open(path, 'rb') as f:
            data = f.read()
        clean = data
        for old in paths:
            clean = clean.replace(old, (b'/alembic' + b'/.' * len(old))[:len(old)])
        if clean != data:
            with open(path, 'wb') as f:
                f.write(clean)
            changed.append(folder)
for folder in sorted(set(changed)):
    if folder.endswith('.framework'):
        subprocess.run(['codesign', '--force', '-s', '-', folder], check=True)
        subprocess.run(['codesign', '--verify', folder], check=True)
left = [p for p in paths if subprocess.run(['grep', '-rqaF', p, payload]).returncode == 0]
if left:
    sys.exit('local paths are still in the app')
PY

rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo "$OUT"
