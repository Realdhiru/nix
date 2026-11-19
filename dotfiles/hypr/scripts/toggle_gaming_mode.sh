#!/usr/bin/env bash
# Fast compatibility wrapper redirecting to mode_ctl.sh
set -euo pipefail
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
exec "$SCRIPT_DIR/mode_ctl.sh" toggle gaming "$@"
