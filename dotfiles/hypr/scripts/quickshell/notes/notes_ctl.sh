#!/usr/bin/env bash
# =============================================================================
# QuickShell Notes Controller (notes_ctl.sh)
# Standalone, atomic state manager for desktop journal and quick notes.
# Licensed under GPL-3.0-or-later.
# =============================================================================
set -euo pipefail

DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_DIR="$DESKTOP_STATE_DIR/notes"
STATE_FILE="$STATE_DIR/notes.json"
LOCK_FILE="$STATE_DIR/.notes.lock"

mkdir -p "$STATE_DIR"

exec 202>"$LOCK_FILE"
flock -w 5 202 || { echo "notes_ctl.sh: lock timeout" >&2; exit 1; }

# Initialize default notes if file does not exist or is invalid JSON
init_state() {
    if [ ! -s "$STATE_FILE" ] || ! jq empty "$STATE_FILE" 2>/dev/null; then
        local today
        today="$(date +'%Y-%m-%d')"
        cat <<EOF > "$STATE_FILE.tmp.$$"
{
  "version": 1,
  "activePageIndex": 0,
  "ui": {
    "visible": true,
    "x": -1,
    "y": -1,
    "w": 340,
    "h": 440
  },
  "pages": [
    {
      "id": "page_1",
      "title": "Desk Scrapbook",
      "date": "$today",
      "items": [
        {
          "id": "note_1",
          "text": "Ripped from the journal: press SUPER + I anywhere to cast a new thought.",
          "created": $(date +%s)
        },
        {
          "id": "note_2",
          "text": "Drag the top antique nail to move this torn sheet anywhere on your desk.",
          "created": $(date +%s)
        },
        {
          "id": "note_3",
          "text": "Drag the curled bottom-right corner to resize, or hit ✕ to hide.",
          "created": $(date +%s)
        }
      ]
    }
  ]
}
EOF
        mv -f "$STATE_FILE.tmp.$$" "$STATE_FILE"
    fi
}

init_state

ACTION="${1:-}"

atomic_write() {
    local filter="$1"
    shift
    jq "$@" "$filter" "$STATE_FILE" > "$STATE_FILE.tmp.$$"
    mv -f "$STATE_FILE.tmp.$$" "$STATE_FILE"
}

case "$ACTION" in
    init)
        init_state
        ;;

    get)
        cat "$STATE_FILE"
        ;;

    add)
        TEXT="${2:-}"
        [ -z "$TEXT" ] && exit 0
        ITEM_ID="note_$(date +%s%N 2>/dev/null || date +%s)_$RANDOM"
        NOW=$(date +%s)
        atomic_write '
            .ui.visible = true |
            .activePageIndex as $idx |
            .pages[$idx].items += [{
                "id": $id,
                "text": $text,
                "created": $now
            }]
        ' --arg id "$ITEM_ID" --arg text "$TEXT" --argjson now "$NOW"
        ;;

    toggle)
        ITEM_ID="${2:-}"
        [ -z "$ITEM_ID" ] && exit 0
        atomic_write '
            .activePageIndex as $idx |
            .pages[$idx].items |= map(
                if .id == $id then .done = (.done | not) else . end
            )
        ' --arg id "$ITEM_ID"
        ;;

    delete)
        ITEM_ID="${2:-}"
        [ -z "$ITEM_ID" ] && exit 0
        atomic_write '
            .activePageIndex as $idx |
            .pages[$idx].items |= map(select(.id != $id))
        ' --arg id "$ITEM_ID"
        ;;

    edit)
        ITEM_ID="${2:-}"
        NEW_TEXT="${3:-}"
        [ -z "$ITEM_ID" ] || [ -z "$NEW_TEXT" ] && exit 0
        atomic_write '
            .activePageIndex as $idx |
            .pages[$idx].items |= map(
                if .id == $id then .text = $text else . end
            )
        ' --arg id "$ITEM_ID" --arg text "$NEW_TEXT"
        ;;

    next-page)
        atomic_write '
            .pages as $p |
            .activePageIndex = ((.activePageIndex + 1) | if . >= ($p | length) then (. - 1) else . end)
        '
        ;;

    prev-page)
        atomic_write '
            .activePageIndex = ((.activePageIndex - 1) | if . < 0 then 0 else . end)
        '
        ;;

    set-page)
        TARGET_PAGE="${2:-0}"
        atomic_write '
            .pages as $p |
            ($t | tonumber) as $req |
            .activePageIndex = (if $req < 0 then 0 elif $req >= ($p | length) then (($p | length) - 1) else $req end)
        ' --arg t "$TARGET_PAGE"
        ;;

    add-page)
        TITLE="${2:-New Page}"
        PAGE_ID="page_$(date +%s%N 2>/dev/null || date +%s)_$RANDOM"
        TODAY="$(date +'%Y-%m-%d')"
        atomic_write '
            .pages += [{
                "id": $pid,
                "title": $title,
                "date": $today,
                "items": []
            }] |
            .activePageIndex = ((.pages | length) - 1)
        ' --arg pid "$PAGE_ID" --arg title "$TITLE" --arg today "$TODAY"
        ;;

    delete-page)
        atomic_write '
            if (.pages | length) > 1 then
                .activePageIndex as $idx |
                .pages = (.pages[:$idx] + .pages[$idx+1:]) |
                .activePageIndex = (if .activePageIndex >= (.pages | length) then ((.pages | length) - 1) else .activePageIndex end)
            else
                .
            end
        '
        ;;

    set-title)
        TITLE="${2:-}"
        [ -z "$TITLE" ] && exit 0
        atomic_write '
            .activePageIndex as $idx |
            .pages[$idx].title = $title
        ' --arg title "$TITLE"
        ;;

    set-geom)
        X="${2:-}"
        Y="${3:-}"
        W="${4:-}"
        H="${5:-}"
        [ -z "$X" ] || [ -z "$Y" ] || [ -z "$W" ] || [ -z "$H" ] && exit 0
        atomic_write '
            .ui.x = ($x | tonumber) |
            .ui.y = ($y | tonumber) |
            .ui.w = ($w | tonumber) |
            .ui.h = ($h | tonumber)
        ' --arg x "$X" --arg y "$Y" --arg w "$W" --arg h "$H"
        ;;

    toggle-visible)
        atomic_write '
            .ui.visible = (.ui.visible | not)
        '
        ;;

    *)
        echo "Usage: $0 {init|get|add <text>|toggle <id>|delete <id>|edit <id> <text>|next-page|prev-page|set-page <idx>|add-page [title]|delete-page|set-title <title>|toggle-visible}" >&2
        exit 1
        ;;
esac
