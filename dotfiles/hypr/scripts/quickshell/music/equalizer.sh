#!/usr/bin/env bash
# Sole owner of the equalizer/effects filter-chain state (eq_state.json) and its runtime controls.
# Usage: equalizer.sh get | apply | render | preset <Off|Stage|Bass|Karaoke|Custom>
#                     | karaoke-level <1|2|3|next> | set_band <1-10> <dB>
#                     | set_fx <id> <value> | save | undo
# Effect ids, ranges and defaults live in effects.json; preset values in presets.json.
set -u

DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$DIR/../../caching.sh"
qs_ensure_cache "music"

STATE_FILE="$QS_STATE_MUSIC/eq_state.json"
PRESETS="$DIR/presets.json"
EFFECTS="$DIR/effects.json"
DEFAULT_STATE='{"b1":0,"b2":0,"b3":0,"b4":0,"b5":0,"b6":0,"b7":0,"b8":0,"b9":0,"b10":0,"preset":"Off","karaoke_level":1,"pending":false}'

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

# State with .fx filled in: the saved values, else the preset's, over the effects.json
# defaults, every value clamped to its range so a bad file can't reach the filter chain.
with_fx() {
    jq -c --slurpfile defs "$EFFECTS" --slurpfile all "$PRESETS" --arg key "$(preset_key "$1")" '
        ($defs[0] | map({(.id): .def}) | add) as $d
        | ($all[0][$key] // {} | del(.bands)) as $p
        | (.fx // $p) as $src
        | .fx = (reduce $defs[0][] as $e ($d;
            .[$e.id] = ((($src[$e.id] // $d[$e.id]) | tonumber) | [., $e.min] | max | [., $e.max] | min)))' <<< "$1"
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
    local s out
    s=$(with_fx "$(state)"); out=$(voicing)
    jq -cn --argjson s "$s" --slurpfile defs "$EFFECTS" --arg out "$out" '
        $s.fx as $f
        | ($defs[0] | map({(.id): .min}) | add) as $min
        | ($f.kar_depth > 0) as $k
        | (if $out == "speaker" then {hpf: 120, sf: 160} else {hpf: 20, sf: 80} end) as $v
        | (if $f.bass_freq <= $min.bass_freq then $v.sf else $f.bass_freq end) as $sf
        | (if $f.hpf_freq <= $min.hpf_freq then $v.hpf else $f.hpf_freq end) as $hpf
        | ($f.width / 100) as $w
        | ($f.reverb_mix / 100) as $rv
        | ([ range(1; 11) as $i | {("eq_band_\($i)_l:Gain"): $s["b\($i)"], ("eq_band_\($i)_r:Gain"): $s["b\($i)"]} ] | add)
          + { "bass_l:Freq": $sf, "bass_r:Freq": $sf, "bass_l:Gain": $f.bass_gain, "bass_r:Gain": $f.bass_gain,
              "treble_l:Freq": $f.treble_freq, "treble_r:Freq": $f.treble_freq,
              "treble_l:Gain": $f.treble_gain, "treble_r:Gain": $f.treble_gain,
              "hpf_l:Freq": $hpf, "hpf_r:Freq": $hpf, "hpf_l:Gain": 0, "hpf_r:Gain": 0,
              "widthL:Gain 1": ((1 + $w) / 2), "widthL:Gain 2": ((1 - $w) / 2),
              "widthR:Gain 1": ((1 + $w) / 2), "widthR:Gain 2": ((1 - $w) / 2),
              "reverb_send:Gain 1": (if $rv > 0 then 0.5 else 0 end), "reverb_send:Gain 2": (if $rv > 0 then 0.5 else 0 end),
              "plate:Reverb time": $f.reverb_time, "plate:Damping": ($f.reverb_damp / 100),
              "reverbL:Gain 2": $rv, "reverbR:Gain 2": $rv,
              "limiter:Input gain (dB)": $f.preamp, "limiter:Limit (dB)": $f.limit, "limiter:Release time (s)": $f.release,
              "finalL:Gain 1": (if $k then 0 else 1 end), "finalR:Gain 1": (if $k then 0 else 1 end),
              "finalL:Gain 2": (if $k then 1 else 0 end), "finalR:Gain 2": (if $k then 1 else 0 end),
              "delayL:Delay (s)": (if $k then 0.021333 else 0 end), "delayR:Delay (s)": (if $k then 0.021333 else 0 end),
              "spectral_karaoke:Depth": (if $k then $f.kar_depth else 0 end),
              "spectral_karaoke:Low Cutoff (Hz)": $f.kar_cutoff, "spectral_karaoke:Air Depth": $f.kar_air,
              "spectral_karaoke:Transient Protection": $f.kar_transient, "spectral_karaoke:Release (ms)": $f.kar_release,
              "spectral_karaoke:Reverb Duck (dB)": $f.kar_duck, "_output": $out }'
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
    write_state "$(with_fx "$(state)" | jq -c --arg o "$(jq -r ._output <<< "$v")" '.output = $o')"
    render "$v"
}

# Manual edits are a draft: heard live, saved only by "save", reverted by "undo".
# The first edit remembers what to return to (a preset, or the saved Custom).
DRAFT_JQ='(if .pending == true then . else .base = {preset: .preset, karaoke_level: .karaoke_level, bands: [range(1; 11) as $i | .["b\($i)"]], fx: .fx} end)'
DRAFT_END='.preset = "Custom" | .pending = true'

set_preset() {
    local name="$1" level="${2:-}" s key
    s=$(state)
    [ -n "$level" ] && s=$(jq -c --argjson l "$level" '.karaoke_level = $l' <<< "$s")
    s=$(jq -c --arg p "$name" '.preset = $p | .pending = false | del(.base)' <<< "$s")
    key=$(preset_key "$s")
    if [ "$name" = Custom ]; then
        s=$(jq -c '. as $s | reduce range(1; 11) as $i ($s; .["b\($i)"] = ($s.custom.bands[$i - 1] // 0))
                   | if .custom.fx then .fx = .custom.fx else del(.fx) end' <<< "$s")
    else
        s=$(jq -c --slurpfile all "$PRESETS" --arg key "$key" \
            '. as $s | reduce range(0; 10) as $i ($s; .["b\($i + 1)"] = $all[0][$key].bands[$i]) | del(.fx)' <<< "$s")
    fi
    write_state "$(with_fx "$s")"
    apply
}

# Drop an unsaved draft: back to the mode it was started from. Nothing to drop = plain apply.
undo_draft() {
    write_state "$(state | jq -c '
        . as $s | ($s.base // null) as $b
        | if $s.pending == true and $b != null then
            reduce range(1; 11) as $i (.; .["b\($i)"] = ($b.bands[$i - 1] // 0))
            | .fx = $b.fx | .preset = $b.preset | .karaoke_level = ($b.karaoke_level // .karaoke_level)
            | .pending = false | del(.base)
          else .pending = false | del(.base) end')"
    apply
}

[ -f "$STATE_FILE" ] || write_state "$DEFAULT_STATE"

case "${1:-}" in
    get) state ;;
    render) render "$(values)" ;;
    apply|output-changed) exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 && apply ;;
    --init) exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 && undo_draft ;;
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
        s=$(with_fx "$(state)")
        write_state "$(jq -c --argjson v "$3" "$DRAFT_JQ | .b$2 = \$v | $DRAFT_END" <<< "$s")"
        apply ;;
    set_fx)
        [[ "${3:-}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] && jq -e --arg id "${2:-}" 'any(.[]; .id == $id)' "$EFFECTS" >/dev/null || exit 1
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        s=$(with_fx "$(state)")
        s=$(jq -c --arg id "$2" --argjson v "$3" "$DRAFT_JQ | .fx[\$id] = \$v | $DRAFT_END" <<< "$s")
        write_state "$(with_fx "$s")"
        apply ;;
    save)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        write_state "$(with_fx "$(state)" | jq -c '.custom = {bands: [range(1; 11) as $i | .["b\($i)"]], fx: .fx} | .preset = "Custom" | .pending = false | del(.base)')"
        apply ;;
    undo)
        exec 200>"$QS_RUN_MUSIC/equalizer.lock"; flock -w 5 200 || exit 1
        undo_draft ;;
    *) echo "usage: $0 get|apply|render|preset <name>|karaoke-level <1-3|next>|set_band <n> <dB>|set_fx <id> <value>|save|undo" >&2; exit 1 ;;
esac
