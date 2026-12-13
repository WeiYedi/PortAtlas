#!/usr/bin/env sh
set -eu
PROJECT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

if command -v pwsh >/dev/null 2>&1; then
  exec pwsh -NoProfile -File "$PROJECT_DIR/scripts/control.ps1" -Action start "$@"
fi
if command -v powershell >/dev/null 2>&1; then
  exec powershell -NoProfile -File "$PROJECT_DIR/scripts/control.ps1" -Action start "$@"
fi

echo "PowerShell 7 (pwsh) is required." >&2
exit 1
