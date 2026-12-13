#!/usr/bin/env bash
# Robust audio output switcher (Speaker <-> Wired Headphones <-> Bluetooth / USB)
set -euo pipefail

pw-cli() { timeout 5 env pw-cli "$@"; }
pw-dump() { timeout 5 env pw-dump "$@"; }
pw-link() { timeout 5 env pw-link "$@"; }
pw-metadata() { timeout 5 env pw-metadata "$@"; }
wpctl() { timeout 5 env wpctl "$@"; }

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
exec 9>"$runtime_dir/cycle-audio-sink.lock"
if ! flock -w 2 9; then
    exit 0
fi

EQ_OUT_ID=$(pw-cli ls Node 2>/dev/null | awk '/id [0-9]+/ {id=$2} /node.name = "effect_output.eq10"/ {gsub(/,/, "", id); print id; exit}' || echo "")
if [ -z "$EQ_OUT_ID" ]; then
    notify-send -a "Audio" -u low "Equalizer Offline" 2>/dev/null || true
    exit 0
fi

# Discover primary onboard ALSA card dynamically (without hardcoded PCI slot)
ALSA_CARD_ID=$(pw-dump Device 2>/dev/null | jq -r '[.[] | select(.info.props["media.class"] == "Audio/Device" and ((.info.props["device.name"] // "") | test("^alsa_card\\.pci-")))][0].id // empty' 2>/dev/null || echo "")

has_hdmi=false
if grep -q "^connected" /sys/class/drm/card*-HDMI*/status 2>/dev/null; then
    has_hdmi=true
fi

# Discover external sinks (Bluetooth / USB) from PipeWire
ext_sinks=$(pw-dump Node 2>/dev/null | jq -c --arg has_hdmi "$has_hdmi" '
  [ .[] | select(
      .info.props["media.class"] == "Audio/Sink" and
      (.info.props["node.name"] | test("effect_input|cava|echo"; "i") | not) and
      (($has_hdmi == "true") or (.info.props["node.name"] | test("HiFi__HDMI") | not)) and
      (
        (.info.props["node.name"] | test("bluez|usb"; "i")) or
        ((.info.props["node.description"] // "") | test("Bluetooth|Buds|AirPods|Earbuds|USB Audio"; "i"))
      )
    ) | {
      id: .id,
      name: .info.props["node.name"],
      desc: (.info.props["node.description"] // .info.props["node.name"])
    }
  ]
')

# Find currently linked sink (skipping visualizers like cava)
cur_target_name=$(pw-link -l 2>/dev/null | awk '/effect_output.eq10:output_FL/ {
    while ((getline line) > 0) {
        if (line !~ /^[ |>-]+/) break;
        sub(/^[ |>-]+/, "", line);
        sub(/:playback_FL.*/, "", line);
        if (line !~ /cava|echo[-_]cancel/ && line != "") {
            print line;
            exit;
        }
    }
}' || echo "")

num_ext=$(echo "$ext_sinks" | jq 'length')

link_eq_to_sink() {
    local target_id="$1"
    local target_node="$2"
    local desc="$3"

    local state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/audio"
    mkdir -p "$state_dir"
    local ts_tmp="$state_dir/manual_cycle_ts.tmp.$$"
    date +%s > "$ts_tmp" && mv -f "$ts_tmp" "$state_dir/manual_cycle_ts"

    if [ -n "$target_id" ]; then
        wpctl set-mute "$target_id" 0 2>/dev/null || true
        pw-metadata -n default "$EQ_OUT_ID" target.node "$target_id" 2>/dev/null || true
    fi

    if [ -n "$cur_target_name" ] && [ "$cur_target_name" != "$target_node" ]; then
        pw-link -d effect_output.eq10:output_FL "${cur_target_name}:playback_FL" 2>/dev/null || true
        pw-link -d effect_output.eq10:output_FR "${cur_target_name}:playback_FR" 2>/dev/null || true
    fi

    pw-link effect_output.eq10:output_FL "${target_node}:playback_FL" 2>/dev/null || true
    pw-link effect_output.eq10:output_FR "${target_node}:playback_FR" 2>/dev/null || true

    notify-send -a "Audio" -t 1500 -u low "$desc" 2>/dev/null || true
}

switch_to_profile() {
    local prof_idx="$1"
    local prof_name="$2"
    local desc="$3"

    if [ -n "$ALSA_CARD_ID" ]; then
        wpctl set-profile "$ALSA_CARD_ID" "$prof_idx" 2>/dev/null || true
    fi

    local sink_info target_node new_sink
    sink_info=$(pw-dump Node 2>/dev/null | jq -r --arg suf "HiFi__${prof_name}__sink" '[.[] | select(.info.props["media.class"] == "Audio/Sink" and ((.info.props["node.name"] // "") | test("^alsa_output\\.pci-.*" + $suf + "$")))][0] | "\(.id)\t\(.info.props["node.name"])"' 2>/dev/null || echo "")
    new_sink="${sink_info%%$'\t'*}"
    target_node="${sink_info#*$'\t'}"
    if [ -z "$target_node" ] || [ "$target_node" = "$sink_info" ]; then
        return 0
    fi

    link_eq_to_sink "$new_sink" "$target_node" "$desc"
}

# Card index of the internal ALSA output, not a fixed 0.
alsa_card() { timeout 3 pw-dump 2>/dev/null | jq -r '[.[] | select((.info.props["node.name"] // "") | startswith("alsa_output.")) | .info.props["alsa.card"] // empty][0] // 0' 2>/dev/null || echo 0; }

# Check if 3.5mm wired headphones are physically plugged in via ALSA kernel jack switch
jack_connected=false
if amixer -c "$(alsa_card)" contents 2>/dev/null | grep -A 2 -i "Headphone Jack" | grep -q "values=on"; then
    jack_connected=true
fi

# Build list of cycle candidates in priority order: Speaker, Headphones (if plugged), External Sinks (Bluetooth, USB)
# Decision tree based on currently linked endpoint
if [ "$num_ext" -gt 0 ]; then
    first_ext=$(echo "$ext_sinks" | jq -c '.[0]')
    ext_id=$(echo "$first_ext" | jq -r '.id')
    ext_name=$(echo "$first_ext" | jq -r '.name')
    ext_desc=$(echo "$first_ext" | jq -r '.desc')

    if [[ "$cur_target_name" == *"Speaker"* ]]; then
        if [ "$jack_connected" = "true" ]; then
            switch_to_profile 1 "Headphones" "Headphones"
        else
            link_eq_to_sink "$ext_id" "$ext_name" "$ext_desc"
        fi
    elif [[ "$cur_target_name" == *"Headphone"* ]]; then
        link_eq_to_sink "$ext_id" "$ext_name" "$ext_desc"
    else
        switch_to_profile 2 "Speaker" "Laptop Speaker"
    fi
else
    # No external Bluetooth/USB: cycle between Speaker and Headphones ONLY if headphones are physically connected
    if [ "$jack_connected" = "true" ]; then
        if [[ "$cur_target_name" == *"Headphone"* ]]; then
            switch_to_profile 2 "Speaker" "Laptop Speaker"
        else
            switch_to_profile 1 "Headphones" "Headphones"
        fi
    else
        # Only speaker is physically available; ensure we stay on Speaker
        switch_to_profile 2 "Speaker" "Laptop Speaker"
    fi
fi
