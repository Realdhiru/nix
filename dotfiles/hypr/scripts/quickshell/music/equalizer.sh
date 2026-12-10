#!/usr/bin/env bash
# Sole owner of the equalizer/karaoke filter-chain state (eq_state.json) and its runtime controls.
# Usage: equalizer.sh get | apply | render | preset <Off|Stage|Bass|Karaoke|Custom>
#                     | karaoke-level <1|2|3|next> | set_band <1-10> <dB>
set -u

DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$DIR/../../caching.sh"
qs_ensure_cache "music"

STATE_FILE="$QS_STATE_MUSIC/eq_state.json"
PRESETS="$DIR/presets.json"
DEFAULT_STATE='{"b1":0,"b2":0,"b3":0,"b4":0,"b5":0,"b6":0,"b7":0,"b8":0,"b9":0,"b10":0,"c1":0,"c2":0,"c3":0,"c4":0,"c5":0,"c6":0,"c7":0,"c8":0,"c9":0,"c10":0,"preset":"Off","karaoke_level":1,"pending":false}'

node_id() {
    pw-cli ls Node 2>/dev/null | awk '/id [0-9]+/ {id=$2} /node.name = "effect_input.eq10"/ {gsub(/,/, "", id); print id; exit}'
}

# Last saved mode. An unreadable file falls back to the last good copy, never to Off,
# so a bad read can't overwrite the chosen mode.
LAST_GOOD="$STATE_FILE.good"
state() {
    jq -c . "$STATE_FILE" 2>/dev/null \
        || jq -c . "$LAST_GOOD" 2>/dev/null \
        || echo "$DEFAULT_STATE"
}

write_state() {
    local tmp="$STATE_FILE.tmp.$$"
    jq -e . >/dev/null 2>&1 <<< "$1" || return 1
    printf '%s\n' "$1" > "$tmp" && mv -f "$tmp" "$STATE_FILE" && cp -f "$STATE_FILE" "$LAST_GOOD"
}

# Preset key in presets.json for the current state ("Custom" has none).
preset_key() {
    local s="$1" p
    p=$(jq -r '.preset // "Off"' <<< "$s")
    [ "$p" = "Karaoke" ] && p="Karaoke$(jq -r '.karaoke_level // 1' <<< "$s")"
    echo "$p"
}

# Internal speakers can't reproduce sub-bass: high-pass them and move the bass shelf up
# to where they still have output. The last detected output is kept in the state file so
# rendering without a running PipeWire (activation, boot) uses it too.
voicing() {
    local target
    target=$(pw-link -l 2>/dev/null | awk '/^effect_output.eq10:output_FL/ {getline; print; exit}')
    case "$target" in
        *Speaker*) echo speaker ;;
        "") state | jq -r '.output // "speaker"' ;;
        *) echo external ;;
    esac
}

# Every filter-chain control for the saved mode, as one JSON object.
values() {
    local s key out
    s=$(state); key=$(preset_key "$s"); out=$(voicing)
    jq -cn --argjson s "$s" --slurpfile all "$PRESETS" --arg key "$key" --arg out "$out" '
        ($all[0][$key] // {shelf: 0, loudness: 0}) as $p
        | ($key | startswith("Karaoke")) as $k
        | (if $out == "speaker" then {hpf: 120, sf: 160} else {hpf: 20, sf: 80} end) as $v
        | ([ range(1; 11) as $i | {("eq_band_\($i)_l:Gain"): $s["b\($i)"], ("eq_band_\($i)_r:Gain"): $s["b\($i)"]} ] | add)
          + { "bass_l:Freq": $v.sf, "bass_r:Freq": $v.sf, "bass_l:Gain": $p.shelf, "bass_r:Gain": $p.shelf,
              "hpf_l:Freq": $v.hpf, "hpf_r:Freq": $v.hpf, "hpf_l:Gain": 0, "hpf_r:Gain": 0,
              "limiter:Input gain (dB)": $p.loudness,
              "finalL:Gain 1": (if $k then 0 else 1 end), "finalR:Gain 1": (if $k then 0 else 1 end),
              "finalL:Gain 2": (if $k then 1 else 0 end), "finalR:Gain 2": (if $k then 1 else 0 end),
              "delayL:Delay (s)": (if $k then 0.021333 else 0 end), "delayR:Delay (s)": (if $k then 0.021333 else 0 end),
              "spectral_karaoke:Depth": (if $k then $p.depth else 0 end),
              "spectral_karaoke:Low Cutoff (Hz)": ($p.cutoff // 150), "spectral_karaoke:Air Depth": ($p.air // 0.2),
              "spectral_karaoke:Reverb Duck (dB)": ($p.duck // 0), "_output": $out }'
}

# Write the PipeWire config with the saved mode so the next PipeWire start needs no restore step.
render() {
    local v="$1" tpl="${XDG_CONFIG_HOME:-$HOME/.config}/pipewire/equalizer.conf.in"
    local out="${XDG_CONFIG_HOME:-$HOME/.config}/pipewire/pipewire.conf.d/99-equalizer-sink.conf"
    [ -f "$tpl" ] || return 0
    mkdir -p "${out%/*}"
    jq -r 'to_entries[] | select(.key | startswith("_") | not) | "s|@\(.key)@|\(.value)|g"' <<< "$v" > "$out.sed.$$"
    if sed -f "$out.sed.$$" "$tpl" > "$out.tmp.$$" && ! grep -q '@[a-zA-Z_]*[:][^@]*@' "$out.tmp.$$"; then
        [ -L "$out" ] && rm -f "$out"
        mv -f "$out.tmp.$$" "$out"
    fi
    rm -f "$out.sed.$$" "$out.tmp.$$"
}

# Live-apply to the running graph (if any), then persist for the next start.
apply() {
    local v id
    v=$(values)
    id=$(node_id)
    [ -n "$id" ] && pw-cli s "$id" Props "$(jq -c '{params: (to_entries | map(select(.key | startswith("_") | not) | .key, .value))}' <<< "$v")" >/dev/null 2>&1
    write_state "$(state | jq -c --arg o "$(jq -r ._output <<< "$v")" '.output = $o')"
    render "$v"
}

set_preset() {
    local name="$1" level="${2:-}" s key
    s=$(state)
    [ -n "$level" ] && s=$(jq -c --argjson l "$level" '.karaoke_level = $l' <<< "$s")
    s=$(jq -c --arg p "$name" '.preset = $p | .pending = false' <<< "$s")
    key=$(preset_key "$s")
    if [ "$name" = Custom ]; then
        s=$(jq -c '. as $s | reduce range(1; 11) as $i ($s; .["b\($i)"] = ($s["c\($i)"] // 0))' <<< "$s")
    else
        s=$(jq -c --slurpfile all "$PRESETS" --arg key "$key" \
            '. as $s | reduce range(0; 10) as $i ($s; .["b\($i + 1)"] = $all[0][$key].bands[$i])' <<< "$s")
    fi
    write_state "$s"
    apply
}


[ -f "$STATE_FILE" ] || write_state "$DEFAULT_STATE"

case "${1:-}" in
    get) state ;;
    render) render "$(values)" ;;
    apply|--init|output-changed) exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 && apply ;;
    preset)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        case "${2:-}" in
            Off|Flat) set_preset Off ;;
            Stage|Bass|Karaoke|Custom) set_preset "$2" ;;
        esac ;;
    karaoke-level)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        lvl="${2:-next}"
        [ "$lvl" = next ] && lvl=$(( $(state | jq -r '.karaoke_level // 1') % 3 + 1 ))
        set_preset Karaoke "$lvl" ;;
    set_band)
        [[ "${2:-}" =~ ^([1-9]|10)$ && "${3:-}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || exit 1
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        write_state "$(state | jq -c --argjson v "$3" ".b$2 = \$v | .preset = \"Custom\" | .pending = false | . as \$s | reduce range(1; 11) as \$i (.; .[\"c\(\$i)\"] = \$s[\"b\(\$i)\"])")"
        apply ;;
    *) echo "usage: $0 get|apply|render|preset <name>|karaoke-level <1-3|next>|set_band <n> <dB>" >&2; exit 1 ;;
esac
