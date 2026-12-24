#!/usr/bin/env bash
# Routes the equalizer's output to a hardware sink.
# The equalizer stays the default sink, so every app goes through it.
#   route_output.sh set <node.name>   route to that sink
#   route_output.sh auto              pick the best connected sink
#   route_output.sh current           print the node.name the equalizer feeds
#   route_output.sh delay get         print active audio delay in ms (0 when off)
#   route_output.sh delay set <ms>    set inline audio delay (0..2000 ms)
set -euo pipefail

pw_cli() { timeout 5 pw-cli "$@"; }
pw_link() { timeout 5 pw-link "$@"; }
wpctl() { timeout 5 env wpctl "$@"; }

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
delay_file="$runtime_dir/audio_delay_ms"
delay_unit="pw-cast-delay"
delay_in="input.cast_delay"
delay_out="output.cast_delay"
choice_file="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/audio/output_choice"
broadcast_file="$runtime_dir/pw_broadcast_active"

node_id() {
    pw_cli ls Node 2>/dev/null | awk -v n="$1" '
        /id [0-9]+/ { id = $2 }
        $0 ~ "node.name = \"" n "\"" { gsub(/,/, "", id); print id; exit }'
}

# Print the sink name directly downstream of a given output port.
port_target() {
    pw_link -l 2>/dev/null | awk -v p="$1" '
        $0 == p {
            getline line
            sub(/^[ |>-]+/, "", line)
            sub(/:(playback|input)_FL.*/, "", line)
            print line
            exit
        }'
}

current_target() {
    local hop
    hop=$(port_target "effect_output.eq10:output_FL")
    if [ "$hop" = "$delay_in" ]; then
        hop=$(port_target "$delay_out:output_FL")
        [ -n "$hop" ] || hop=$(cat "$choice_file" 2>/dev/null || true)
    fi
    printf '%s\n' "$hop"
}

delay_get() {
    if systemctl --user is-active --quiet "$delay_unit" 2>/dev/null && [ -s "$delay_file" ]; then
        cat "$delay_file"
    else
        echo 0
    fi
}

unlink_pair() {
    local src="$1" dst="$2" src_port="${3:-output}" dst_port="${4:-playback}"
    pw_link -d "${src}:${src_port}_FL" "${dst}:${dst_port}_FL" 2>/dev/null || true
    pw_link -d "${src}:${src_port}_FR" "${dst}:${dst_port}_FR" 2>/dev/null || true
}

link_pair() {
    local src="$1" dst="$2" src_port="${3:-output}" dst_port="${4:-playback}"
    pw_link "${src}:${src_port}_FL" "${dst}:${dst_port}_FL" 2>/dev/null || true
    pw_link "${src}:${src_port}_FR" "${dst}:${dst_port}_FR" 2>/dev/null || true
}

stop_delay_unit() {
    systemctl --user stop "$delay_unit" >/dev/null 2>&1 || true
    systemctl --user reset-failed "$delay_unit" >/dev/null 2>&1 || true
}

set_target() {
    local name="$1" tid cur d_ms delay_in_id
    tid=$(node_id "$name")
    [ -n "$tid" ] || { echo "no such sink: $name" >&2; return 1; }
    cur=$(current_target)
    d_ms=$(delay_get)

    # Keep the equalizer as the default sink, so the chain stays in the path.
    wpctl set-default "$eq_in" 2>/dev/null || true
    wpctl set-mute "$tid" 0 2>/dev/null || true

    if [ "$d_ms" -gt 0 ] && delay_in_id=$(node_id "$delay_in") && [ -n "$delay_in_id" ]; then
        pw-metadata -n default "$eq_out" target.node "$delay_in_id" 2>/dev/null || true
        if [ -n "$cur" ] && [ "$cur" != "$name" ]; then
            unlink_pair "$delay_out" "$cur" "output" "playback"
        fi
        unlink_pair "effect_output.eq10" "$name" "output" "playback"
        link_pair "effect_output.eq10" "$delay_in" "output" "input"
        link_pair "$delay_out" "$name" "output" "playback"
    else
        pw-metadata -n default "$eq_out" target.node "$tid" 2>/dev/null || true
        if [ -n "$cur" ] && [ "$cur" != "$name" ]; then
            unlink_pair "effect_output.eq10" "$cur" "output" "playback"
        fi
        link_pair "effect_output.eq10" "$name" "output" "playback"
    fi

    # Remember the choice so a Quickshell or PipeWire restart keeps it.
    mkdir -p "${choice_file%/*}"
    printf '%s\n' "$name" > "$choice_file"
}

delay_set() {
    local raw="${1:-0}" ms target tid sec delay_in_id
    [[ "$raw" =~ ^[0-9]+$ ]] || { echo "invalid delay ms: $raw" >&2; return 2; }
    ms="$raw"
    [ "$ms" -gt 2000 ] && ms=2000

    exec 9>"$runtime_dir/audio-route.lock"
    flock -w 5 9 || { echo "route_output.sh: lock timed out" >&2; return 1; }

    if [ -f "$broadcast_file" ]; then
        "$(dirname "$(realpath "$0")")/../../pw-broadcast" off >/dev/null 2>&1 || true
    fi

    target=$(current_target)
    if [ -z "$target" ]; then
        target=$(cat "$choice_file" 2>/dev/null || true)
    fi
    if [ -z "$target" ]; then
        target=$(auto_pick || true)
    fi
    [ -n "$target" ] || { echo "no output sink found" >&2; return 1; }
    tid=$(node_id "$target")
    [ -n "$tid" ] || { echo "no such sink: $target" >&2; return 1; }

    if [ "$ms" -eq 0 ]; then
        rm -f "$delay_file"
        link_pair "effect_output.eq10" "$target" "output" "playback"
        pw-metadata -n default "$eq_out" target.node "$tid" 2>/dev/null || true
        stop_delay_unit
        return 0
    fi

    sec=$(awk -v m="$ms" 'BEGIN { printf "%.3f", m / 1000 }')
    stop_delay_unit

    # Start the loopback after stopping the old one, then splice it in atomically.
    local tmp_fifo mon_pid got_in=0 got_out=0 line
    tmp_fifo="$(mktemp -u "$runtime_dir/pw-delay-wait.XXXXXX")"
    mkfifo "$tmp_fifo"
    timeout 3 pw-mon --no-colors 2>/dev/null > "$tmp_fifo" &
    mon_pid=$!

    systemd-run --user --unit="$delay_unit" --collect \
        pw-loopback -n cast_delay --delay "$sec" \
        -i '{ node.autoconnect = false }' \
        -o '{ node.autoconnect = false }' >/dev/null 2>&1

    while IFS= read -r line; do
        case "$line" in
            *'object.path = "input.cast_delay:input_1"'*) got_in=1 ;;
            *'object.path = "output.cast_delay:output_1"'*) got_out=1 ;;
        esac
        if [ "$got_in" -eq 1 ] && [ "$got_out" -eq 1 ]; then
            break
        fi
    done < "$tmp_fifo"
    kill "$mon_pid" 2>/dev/null || true
    wait "$mon_pid" 2>/dev/null || true
    rm -f "$tmp_fifo"

    if [ "$got_in" -ne 1 ] || [ "$got_out" -ne 1 ]; then
        stop_delay_unit
        echo "failed to initialize cast_delay loopback" >&2
        return 1
    fi

    delay_in_id=$(node_id "$delay_in")
    wpctl set-default "$eq_in" 2>/dev/null || true
    wpctl set-mute "$tid" 0 2>/dev/null || true
    unlink_pair "effect_output.eq10" "$target" "output" "playback"
    link_pair "effect_output.eq10" "$delay_in" "output" "input"
    link_pair "$delay_out" "$target" "output" "playback"
    [ -n "$delay_in_id" ] && pw-metadata -n default "$eq_out" target.node "$delay_in_id" 2>/dev/null || true
    printf '%s\n' "$ms" > "$delay_file"
}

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
if [ "${1:-}" = "delay" ] && [ "${2:-}" = "get" ]; then delay_get; exit 0; fi

eq_in=$(node_id effect_input.eq10)
eq_out=$(node_id effect_output.eq10)
[ -n "$eq_in" ] || { echo "equalizer sink is not running" >&2; exit 1; }

# Multi-output broadcast (pw-broadcast, F6) owns the links while it is on.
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
    delay)
        case "${2:-get}" in
            get) delay_get ;;
            set) delay_set "${3:?ms required}" ;;
            *)   echo "usage: $0 delay {get|set <0-2000>}" >&2; exit 2 ;;
        esac ;;
    *)       echo "usage: $0 set <node.name> | auto | restore | current | delay {get|set <ms>}" >&2; exit 2 ;;
esac
