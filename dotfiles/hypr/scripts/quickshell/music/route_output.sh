#!/usr/bin/env bash
# Routes the equalizer's output to a hardware sink.
# The equalizer stays the default sink, so every app goes through it.
#   route_output.sh set <node.name>   route to that sink
#   route_output.sh auto              pick the best connected sink
#   route_output.sh current           print the node.name the equalizer feeds
set -euo pipefail

pw_cli() { timeout 5 pw-cli "$@"; }
pw_link() { timeout 5 pw-link "$@"; }
wpctl() { timeout 5 env wpctl "$@"; }

node_id() {
    pw_cli ls Node 2>/dev/null | awk -v n="$1" '
        /id [0-9]+/ { id = $2 }
        $0 ~ "node.name = \"" n "\"" { gsub(/,/, "", id); print id; exit }'
}

current_target() {
    pw_link -l 2>/dev/null | awk '
        /^effect_output.eq10:output_FL/ {
            getline line
            sub(/^[ |>-]+/, "", line)
            sub(/:playback_FL.*/, "", line)
            print line
            exit
        }'
}

eq_in=$(node_id effect_input.eq10)
eq_out=$(node_id effect_output.eq10)

set_target() {
    local name="$1" tid cur
    tid=$(node_id "$name")
    [ -n "$tid" ] || { echo "no such sink: $name" >&2; return 1; }
    cur=$(current_target)

    # Keep the equalizer as the default sink, so the chain stays in the path.
    wpctl set-default "$eq_in" 2>/dev/null || true
    wpctl set-mute "$tid" 0 2>/dev/null || true
    pw-metadata -n default "$eq_out" target.node "$tid" 2>/dev/null || true

    if [ -n "$cur" ] && [ "$cur" != "$name" ]; then
        pw_link -d "effect_output.eq10:output_FL" "$cur:playback_FL" 2>/dev/null || true
        pw_link -d "effect_output.eq10:output_FR" "$cur:playback_FR" 2>/dev/null || true
    fi
    pw_link "effect_output.eq10:output_FL" "$name:playback_FL" 2>/dev/null || true
    pw_link "effect_output.eq10:output_FR" "$name:playback_FR" 2>/dev/null || true

    # Remember the choice so a Quickshell or PipeWire restart keeps it.
    mkdir -p "${choice_file%/*}"
    printf '%s\n' "$name" > "$choice_file"
}

choice_file="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/audio/output_choice"

# Priority among usable outputs: Bluetooth, then USB, then headphone jack, then speaker.
auto_pick() {
    local usable pattern hit
    usable=$(list_outputs)
    for pattern in '^bluez_output\.' 'usb' 'Headphone' 'Speaker'; do
        hit=$(grep -E "$pattern" <<< "$usable" | head -1 || true)
        if [ -n "$hit" ]; then echo "$hit"; return 0; fi
    done
    # Anything usable that matched no pattern.
    head -1 <<< "$usable"
}

# Outputs that can actually play: Bluetooth sinks, and ALSA sinks whose port is
# plugged in or unknown (an unplugged HDMI port or jack reports "no").
list_outputs() {
    pw-dump 2>/dev/null | jq -r '
        (map(select(.type == "PipeWire:Interface:Device")) | map({
            key: (.id | tostring),
            value: [.info.params.EnumRoute[]? | select(.direction == "Output") | {dev: .devices[0], avail: .available}]
        }) | from_entries) as $routes
        | .[] | select(.type == "PipeWire:Interface:Node")
        | (.info.props["node.name"] // "") as $n
        | if ($n | test("^bluez_output\\.")) then $n
          elif ($n | test("^alsa_output\\.")) then
            (((.info.props["device.id"] | tostring)) as $d
             | (.info.props["card.profile.device"]) as $pd
             | ((($routes[$d] // []) | map(select(.dev == $pd)) | first | .avail) // "unknown") as $a
             | select($a == "yes" or $a == "unknown") | $n)
          else empty end' 2>/dev/null
}

if [ "${1:-}" = "list" ]; then list_outputs; exit 0; fi

[ -n "$eq_in" ] || { echo "equalizer sink is not running" >&2; exit 1; }

# Multi-output broadcast (pw-broadcast, F6) owns the links while it is on.
broadcast_file="${XDG_RUNTIME_DIR:-/run/user/$UID}/pw_broadcast_active"

case "${1:-}" in
    set)
        if [ -f "$broadcast_file" ]; then
            "$(dirname "$(realpath "$0")")/../../pw-broadcast" off >/dev/null 2>&1 || true
        fi
        set_target "${2:?node.name required}" ;;
    auto)
        # A device was added: take the best usable one.
        [ -f "$broadcast_file" ] && exit 0
        target=$(auto_pick) && set_target "$target" ;;
    restore)
        # Startup or a device was removed: keep the saved choice if it is still usable.
        [ -f "$broadcast_file" ] && exit 0
        saved=$(cat "$choice_file" 2>/dev/null || true)
        usable=$(list_outputs)
        if [ -n "$saved" ] && grep -qx "$saved" <<< "$usable"; then
            set_target "$saved"
        else
            target=$(auto_pick) && set_target "$target"
        fi ;;
    current) current_target ;;
    *)       echo "usage: $0 set <node.name> | auto | current" >&2; exit 2 ;;
esac
