#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Apply Pocket.app/Contents/MacOS/ApplyPocket"
if [[ ! -x "$APP" ]]; then printf 'FAIL: native app executable is missing\n'; exit 1; fi
"$APP" --self-test
