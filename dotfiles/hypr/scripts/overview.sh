#!/usr/bin/env bash
# Drive the QuickShell workspace overview: overview.sh {toggle|show|hide}
set -euo pipefail
action="${1:-toggle}"
qs_bin=quickshell
command -v "$qs_bin" >/dev/null 2>&1 || qs_bin=qs
exec timeout 5 "$qs_bin" ipc -p "$HOME/.config/hypr/scripts/quickshell/Shell.qml" call overview "$action"
