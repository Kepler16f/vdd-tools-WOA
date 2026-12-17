#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec powershell.exe -NoProfile -File ./Restore-UUClient.ps1 "$@"
