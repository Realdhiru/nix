#!/usr/bin/env bash
# Fast wrapper redirecting to pw-broadcast
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"

CMD="${1:-toggle}"
if [ "$#" -gt 0 ]; then
    shift
fi

if [ -x "$SCRIPT_DIR/pw-broadcast" ]; then
    exec "$SCRIPT_DIR/pw-broadcast" "$CMD" "$@"
elif command -v pw-broadcast >/dev/null 2>&1; then
    exec pw-broadcast "$CMD" "$@"
else
    notify-send -a "Audio" -u critical "Broadcast Missing"
    exit 1
fi
