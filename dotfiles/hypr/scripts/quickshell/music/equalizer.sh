#!/usr/bin/env bash
# Sole owner of the equalizer/karaoke filter-chain state (eq_state.json) and its runtime controls.
# Usage: equalizer.sh get | apply | watch | preset <Off|Stage|Bass|Karaoke>
#                     | karaoke-level <1|2|3|next> | set_band <1-10> <dB>
set -u

DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$DIR/../../caching.sh"
qs_ensure_cache "music"

STATE_FILE="$QS_STATE_MUSIC/eq_state.json"
PRESETS="$DIR/presets.json"
DEFAULT_STATE='{"b1":0,"b2":0,"b3":0,"b4":0,"b5":0,"b6":0,"b7":0,"b8":0,"b9":0,"b10":0,"preset":"Off","karaoke_level":1,"pending":false}'

node_id() {
    pw-cli ls Node 2>/dev/null | awk '/id [0-9]+/ {id=$2} /node.name = "effect_input.eq10"/ {gsub(/,/, "", id); print id; exit}'
}

state() { jq -c . "$STATE_FILE" 2>/dev/null || echo "$DEFAULT_STATE"; }

write_state() {
    local tmp="$STATE_FILE.tmp.$$"
    printf '%s\n' "$1" > "$tmp" && mv -f "$tmp" "$STATE_FILE"
}

# Preset key in presets.json for the current state ("Custom" has none).
preset_key() {
    local s="$1" p
    p=$(jq -r '.preset // "Off"' <<< "$s")
    [ "$p" = "Karaoke" ] && p="Karaoke$(jq -r '.karaoke_level // 1' <<< "$s")"
    echo "$p"
}

# Internal speakers can't reproduce sub-bass: high-pass them and move the bass shelf up
# to where they still have output, so bass boosts stay audible without overdriving the driver.
voicing() {
    local target
    target=$(pw-link -l 2>/dev/null | awk '/^effect_output.eq10:output_FL/ {getline; print; exit}')
    if [[ "$target" == *Speaker* ]]; then echo "120 160"; else echo "20 80"; fi
}

apply() {
    local s key id hpf shelf_f
    s=$(state)
    key=$(preset_key "$s")
    id=$(node_id)
    [ -n "$id" ] || return 0
    read -r hpf shelf_f < <(voicing)

    jq -rn --argjson s "$s" --slurpfile all "$PRESETS" --arg key "$key" \
           --argjson hpf "$hpf" --argjson sf "$shelf_f" '
        ($all[0][$key] // {shelf: 0, loudness: 0}) as $p
        | ($key | startswith("Karaoke")) as $k
        | [ range(1; 11) as $i | ("eq_band_\($i)_l:Gain", $s["b\($i)"], "eq_band_\($i)_r:Gain", $s["b\($i)"]) ]
          + [ "bass_l:Freq", $sf, "bass_r:Freq", $sf, "bass_l:Gain", $p.shelf, "bass_r:Gain", $p.shelf,
              "hpf_l:Freq", $hpf, "hpf_r:Freq", $hpf,
              "limiter:Input gain (dB)", $p.loudness,
              "finalL:Gain 1", (if $k then 0 else 1 end), "finalR:Gain 1", (if $k then 0 else 1 end),
              "finalL:Gain 2", (if $k then 1 else 0 end), "finalR:Gain 2", (if $k then 1 else 0 end),
              "delayL:Delay (s)", (if $k then 0.021333 else 0 end), "delayR:Delay (s)", (if $k then 0.021333 else 0 end),
              "spectral_karaoke:Depth", (if $k then $p.depth else 0 end) ]
          + (if $k then [ "spectral_karaoke:Low Cutoff (Hz)", $p.cutoff, "spectral_karaoke:Air Depth", $p.air,
                          "spectral_karaoke:Reverb Duck (dB)", $p.duck ] else [] end)
        | "{ \"params\": \(tojson) }"' | { read -r props; pw-cli s "$id" Props "$props" >/dev/null 2>&1; }
}

set_preset() {
    local name="$1" level="${2:-}" s key
    s=$(state)
    [ -n "$level" ] && s=$(jq -c --argjson l "$level" '.karaoke_level = $l' <<< "$s")
    s=$(jq -c --arg p "$name" '.preset = $p | .pending = false' <<< "$s")
    key=$(preset_key "$s")
    s=$(jq -c --slurpfile all "$PRESETS" --arg key "$key" \
        '. as $s | reduce range(0; 10) as $i ($s; .["b\($i + 1)"] = $all[0][$key].bands[$i])' <<< "$s")
    write_state "$s"
    apply
}

# Re-apply on every graph (re)creation and whenever the equalizer output moves to another device.
watch() {
    apply
    local port=""
    pw-link -m -l 2>/dev/null | while IFS= read -r line; do
        case "$line" in
            "+  |-> "*) [ "$port" = "effect_output.eq10:output_FL" ] && apply ;;
            [+-][!\ ]*) port="${line:1}" ;;
        esac
    done
}

[ -f "$STATE_FILE" ] || write_state "$DEFAULT_STATE"

case "${1:-}" in
    get) state ;;
    watch) watch ;;
    apply|--init) exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 && apply ;;
    preset)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        case "${2:-}" in
            Off|Flat) set_preset Off ;;
            Stage|Bass|Karaoke) set_preset "$2" ;;
        esac ;;
    karaoke-level)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        lvl="${2:-next}"
        [ "$lvl" = next ] && lvl=$(( $(state | jq -r '.karaoke_level // 1') % 3 + 1 ))
        set_preset Karaoke "$lvl" ;;
    set_band)
        [[ "${2:-}" =~ ^([1-9]|10)$ && "${3:-}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || exit 1
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        write_state "$(state | jq -c --argjson v "$3" ".b$2 = \$v | .preset = \"Custom\" | .pending = false")"
        apply ;;
    *) echo "usage: $0 get|apply|watch|preset <name>|karaoke-level <1-3|next>|set_band <n> <dB>" >&2; exit 1 ;;
esac
