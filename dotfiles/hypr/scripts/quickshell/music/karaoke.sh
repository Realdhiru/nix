#!/usr/bin/env bash
# karaoke [on|off|toggle|cycle|status]
set -eu

exec 201>"${XDG_RUNTIME_DIR:-/run/user/1000}/karaoke.lock"
flock -w 5 201 || { echo "karaoke: operation lock timed out" >&2; exit 1; }

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/audio"
KARAOKE_STATE="${STATE_DIR}/karaoke.json"
EQ_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/quickshell/music/eq_state.json"
mkdir -p "$STATE_DIR"

get_eq_node_id() {
  local nid
  nid=$(timeout 2 pw-cli ls Node 2>/dev/null | awk '/id [0-9]+/ {id=$2} /node.name = "effect_input.eq10"/ {gsub(/,/, "", id); print id; exit}' || true)
  if [ -z "$nid" ]; then
    notify-send -a "Karaoke" -u low "Equalizer Offline" 2>/dev/null || true
    echo "effect_input.eq10 not found" >&2
    exit 0
  fi
  echo "$nid"
}

load_state() {
  if [ -f "$KARAOKE_STATE" ]; then
    cur_enabled=$(jq -r '.enabled // false' "$KARAOKE_STATE" 2>/dev/null || echo "false")
  else
    cur_enabled="false"
  fi
}

save_state() {
  local en="$1"
  local tmp="${KARAOKE_STATE}.tmp.$$"
  jq -n -c --argjson en "$en" '{"enabled": $en}' > "$tmp" 2>/dev/null && mv "$tmp" "$KARAOKE_STATE"
}

set_mix() {
  local nid
  nid=$(get_eq_node_id)
  timeout 2 pw-cli s "$nid" Props "{ params = [ \"finalL:Gain 1\" $1 \"finalL:Gain 2\" $2 \"finalR:Gain 1\" $1 \"finalR:Gain 2\" $2 ] }" >/dev/null 2>&1 || true
}

# USER PREFERENCES:
# - Lead singer eliminated via Center-Channel Extraction (Depth 0.98, Low Cutoff 100 Hz).
# - Panned instruments (guitars, synths, flutes) preserved at full volume in positive stereo phase.
# - Coherence-gated localized reverb ducking (1.0 dB) cleans diffuse vocal tails while keeping stereo instruments 100% immune.
# - Neutral mid presence (0 dB @ 500-1000 Hz) preserves acoustic instrument warmth and body.
apply_profile() {
  local prof="${1:-detail}"
  local nid
  nid=$(get_eq_node_id)
  set_mix 0.0 1.0
  save_state true
  local tmp="${EQ_STATE}.tmp.$$"

  case "$prof" in
    1|detail|micro)
      timeout 2 pw-cli s "$nid" Props "{ params = [ \
        \"spectral_karaoke:Depth\" 0.94 \
        \"spectral_karaoke:Low Cutoff (Hz)\" 140.0 \
        \"spectral_karaoke:Air Depth\" 0.15 \
        \"spectral_karaoke:Transient Protection\" 0.0 \
        \"spectral_karaoke:Release (ms)\" 40.0 \
        \"spectral_karaoke:Reverb Duck (dB)\" 0.0 \
        \"eq_band_1_l:Gain\" 2 \"eq_band_1_r:Gain\" 2 \
        \"eq_band_2_l:Gain\" 2 \"eq_band_2_r:Gain\" 2 \
        \"eq_band_3_l:Gain\" 2 \"eq_band_3_r:Gain\" 2 \
        \"eq_band_4_l:Gain\" 1 \"eq_band_4_r:Gain\" 1 \
        \"eq_band_5_l:Gain\" 0 \"eq_band_5_r:Gain\" 0 \
        \"eq_band_6_l:Gain\" 1 \"eq_band_6_r:Gain\" 1 \
        \"eq_band_7_l:Gain\" 3 \"eq_band_7_r:Gain\" 3 \
        \"eq_band_8_l:Gain\" 4 \"eq_band_8_r:Gain\" 4 \
        \"eq_band_9_l:Gain\" 3 \"eq_band_9_r:Gain\" 3 \
        \"eq_band_10_l:Gain\" 3 \"eq_band_10_r:Gain\" 3 \
      ] }" >/dev/null 2>&1 || true
      [ -f "$EQ_STATE" ] && jq -c '.b1=2 | .b2=2 | .b3=2 | .b4=1 | .b5=0 | .b6=1 | .b7=3 | .b8=4 | .b9=3 | .b10=3 | .preset="Karaoke" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
      echo "detail" > "${STATE_DIR}/karaoke_profile.txt"
      notify-send -a "Karaoke" -u low "Karaoke: 1/4 Niche Detail" "Subtle melodies & ambient sparkle" 2>/dev/null || true
      echo "Profile 1: Niche Detail Revealer"
      ;;

    2|balanced|stage)
      timeout 2 pw-cli s "$nid" Props "{ params = [ \
        \"spectral_karaoke:Depth\" 0.96 \
        \"spectral_karaoke:Low Cutoff (Hz)\" 100.0 \
        \"spectral_karaoke:Air Depth\" 0.08 \
        \"spectral_karaoke:Transient Protection\" 0.0 \
        \"spectral_karaoke:Release (ms)\" 40.0 \
        \"spectral_karaoke:Reverb Duck (dB)\" 0.8 \
        \"eq_band_1_l:Gain\" 3 \"eq_band_1_r:Gain\" 3 \
        \"eq_band_2_l:Gain\" 3 \"eq_band_2_r:Gain\" 3 \
        \"eq_band_3_l:Gain\" 2 \"eq_band_3_r:Gain\" 2 \
        \"eq_band_4_l:Gain\" 1 \"eq_band_4_r:Gain\" 1 \
        \"eq_band_5_l:Gain\" 0 \"eq_band_5_r:Gain\" 0 \
        \"eq_band_6_l:Gain\" 0 \"eq_band_6_r:Gain\" 0 \
        \"eq_band_7_l:Gain\" 1 \"eq_band_7_r:Gain\" 1 \
        \"eq_band_8_l:Gain\" 2 \"eq_band_8_r:Gain\" 2 \
        \"eq_band_9_l:Gain\" 2 \"eq_band_9_r:Gain\" 2 \
        \"eq_band_10_l:Gain\" 2 \"eq_band_10_r:Gain\" 2 \
      ] }" >/dev/null 2>&1 || true
      [ -f "$EQ_STATE" ] && jq -c '.b1=3 | .b2=3 | .b3=2 | .b4=1 | .b5=0 | .b6=0 | .b7=1 | .b8=2 | .b9=2 | .b10=2 | .preset="Karaoke" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
      echo "balanced" > "${STATE_DIR}/karaoke_profile.txt"
      notify-send -a "Karaoke" -u low "Karaoke: 2/4 Stage Balance" "Full acoustic body & vocal cut" 2>/dev/null || true
      echo "Profile 2: Stage Balance"
      ;;

    3|deep|kill)
      timeout 2 pw-cli s "$nid" Props "{ params = [ \
        \"spectral_karaoke:Depth\" 0.99 \
        \"spectral_karaoke:Low Cutoff (Hz)\" 90.0 \
        \"spectral_karaoke:Air Depth\" 0.03 \
        \"spectral_karaoke:Transient Protection\" 0.0 \
        \"spectral_karaoke:Release (ms)\" 40.0 \
        \"spectral_karaoke:Reverb Duck (dB)\" 2.0 \
        \"eq_band_1_l:Gain\" 3 \"eq_band_1_r:Gain\" 3 \
        \"eq_band_2_l:Gain\" 3 \"eq_band_2_r:Gain\" 3 \
        \"eq_band_3_l:Gain\" 2 \"eq_band_3_r:Gain\" 2 \
        \"eq_band_4_l:Gain\" 1 \"eq_band_4_r:Gain\" 1 \
        \"eq_band_5_l:Gain\" -1 \"eq_band_5_r:Gain\" -1 \
        \"eq_band_6_l:Gain\" -1 \"eq_band_6_r:Gain\" -1 \
        \"eq_band_7_l:Gain\" 0 \"eq_band_7_r:Gain\" 0 \
        \"eq_band_8_l:Gain\" 2 \"eq_band_8_r:Gain\" 2 \
        \"eq_band_9_l:Gain\" 3 \"eq_band_9_r:Gain\" 3 \
        \"eq_band_10_l:Gain\" 3 \"eq_band_10_r:Gain\" 3 \
      ] }" >/dev/null 2>&1 || true
      [ -f "$EQ_STATE" ] && jq -c '.b1=3 | .b2=3 | .b3=2 | .b4=1 | .b5=-1 | .b6=-1 | .b7=0 | .b8=2 | .b9=3 | .b10=3 | .preset="Karaoke" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
      echo "deep" > "${STATE_DIR}/karaoke_profile.txt"
      notify-send -a "Karaoke" -u low "Karaoke: 3/4 Deep Vocal Kill" "Maximum suppression for singing" 2>/dev/null || true
      echo "Profile 3: Deep Vocal Kill"
      ;;

    4|ambient|spatial)
      timeout 2 pw-cli s "$nid" Props "{ params = [ \
        \"spectral_karaoke:Depth\" 0.50 \
        \"spectral_karaoke:Low Cutoff (Hz)\" 150.0 \
        \"spectral_karaoke:Air Depth\" 0.50 \
        \"spectral_karaoke:Transient Protection\" 0.0 \
        \"spectral_karaoke:Release (ms)\" 60.0 \
        \"spectral_karaoke:Reverb Duck (dB)\" 0.0 \
        \"eq_band_1_l:Gain\" 2 \"eq_band_1_r:Gain\" 2 \
        \"eq_band_2_l:Gain\" 3 \"eq_band_2_r:Gain\" 3 \
        \"eq_band_3_l:Gain\" 3 \"eq_band_3_r:Gain\" 3 \
        \"eq_band_4_l:Gain\" 2 \"eq_band_4_r:Gain\" 2 \
        \"eq_band_5_l:Gain\" 1 \"eq_band_5_r:Gain\" 1 \
        \"eq_band_6_l:Gain\" 1 \"eq_band_6_r:Gain\" 1 \
        \"eq_band_7_l:Gain\" 2 \"eq_band_7_r:Gain\" 2 \
        \"eq_band_8_l:Gain\" 3 \"eq_band_8_r:Gain\" 3 \
        \"eq_band_9_l:Gain\" 4 \"eq_band_9_r:Gain\" 4 \
        \"eq_band_10_l:Gain\" 3 \"eq_band_10_r:Gain\" 3 \
      ] }" >/dev/null 2>&1 || true
      [ -f "$EQ_STATE" ] && jq -c '.b1=2 | .b2=3 | .b3=3 | .b4=2 | .b5=1 | .b6=1 | .b7=2 | .b8=3 | .b9=4 | .b10=3 | .preset="Karaoke" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
      echo "ambient" > "${STATE_DIR}/karaoke_profile.txt"
      notify-send -a "Karaoke" -u low "Karaoke: 4/4 Ambient Spatializer" "Lush surround, zero pad loss" 2>/dev/null || true
      echo "Profile 4: Ambient Spatializer"
      ;;

    *)
      echo "Usage: karaoke profile [1|detail|2|balanced|3|deep|4|ambient]"
      ;;
  esac
}

cycle_profile() {
  local cur_prof="detail"
  if [ -f "${STATE_DIR}/karaoke_profile.txt" ]; then
    cur_prof=$(cat "${STATE_DIR}/karaoke_profile.txt" 2>/dev/null || echo "detail")
  fi
  local next_prof="detail"
  case "$cur_prof" in
    detail|1)   next_prof="balanced" ;;
    balanced|2) next_prof="deep" ;;
    deep|3)     next_prof="ambient" ;;
    ambient|4)  next_prof="detail" ;;
    *)          next_prof="detail" ;;
  esac
  apply_profile "$next_prof"
}

apply_preset_params() {
  local cur_prof="detail"
  if [ -f "${STATE_DIR}/karaoke_profile.txt" ]; then
    cur_prof=$(cat "${STATE_DIR}/karaoke_profile.txt" 2>/dev/null || echo "detail")
  fi
  apply_profile "$cur_prof"
}

update_eq_preset() {
  [ "${no_eq:-}" = "--no-eq" ] && return 0
  local p="$1"
  if [ -f "$EQ_STATE" ]; then
    local tmp="${EQ_STATE}.tmp.$$"
    if [ "$p" = "Karaoke" ]; then
      jq -c '.b1=2 | .b2=2 | .b3=2 | .b4=1 | .b5=0 | .b6=0 | .b7=1 | .b8=2 | .b9=2 | .b10=2 | .preset="Karaoke" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
      local nid
      nid=$(get_eq_node_id 2>/dev/null || true)
      if [ -n "$nid" ]; then
        pw-cli s "$nid" Props "{ params = [ \
          \"eq_band_1_l:Gain\" 2 \"eq_band_1_r:Gain\" 2 \
          \"eq_band_2_l:Gain\" 2 \"eq_band_2_r:Gain\" 2 \
          \"eq_band_3_l:Gain\" 2 \"eq_band_3_r:Gain\" 2 \
          \"eq_band_4_l:Gain\" 1 \"eq_band_4_r:Gain\" 1 \
          \"eq_band_5_l:Gain\" 0 \"eq_band_5_r:Gain\" 0 \
          \"eq_band_6_l:Gain\" 0 \"eq_band_6_r:Gain\" 0 \
          \"eq_band_7_l:Gain\" 1 \"eq_band_7_r:Gain\" 1 \
          \"eq_band_8_l:Gain\" 2 \"eq_band_8_r:Gain\" 2 \
          \"eq_band_9_l:Gain\" 2 \"eq_band_9_r:Gain\" 2 \
          \"eq_band_10_l:Gain\" 2 \"eq_band_10_r:Gain\" 2 \
        ] }" >/dev/null 2>&1 || true
      fi
    elif [ "$p" = "Off" ]; then
      local cur_p
      cur_p=$(jq -r '.preset // "Off"' "$EQ_STATE" 2>/dev/null || echo "Off")
      if [ "$cur_p" = "Karaoke" ]; then
        jq -c '.b1=0 | .b2=0 | .b3=0 | .b4=0 | .b5=0 | .b6=0 | .b7=0 | .b8=0 | .b9=0 | .b10=0 | .preset="Off" | .pending=false' "$EQ_STATE" > "$tmp" 2>/dev/null && mv "$tmp" "$EQ_STATE"
        local nid
        nid=$(get_eq_node_id 2>/dev/null || true)
        if [ -n "$nid" ]; then
          pw-cli s "$nid" Props "{ params = [ \
            \"eq_band_1_l:Gain\" 0 \"eq_band_1_r:Gain\" 0 \
            \"eq_band_2_l:Gain\" 0 \"eq_band_2_r:Gain\" 0 \
            \"eq_band_3_l:Gain\" 0 \"eq_band_3_r:Gain\" 0 \
            \"eq_band_4_l:Gain\" 0 \"eq_band_4_r:Gain\" 0 \
            \"eq_band_5_l:Gain\" 0 \"eq_band_5_r:Gain\" 0 \
            \"eq_band_6_l:Gain\" 0 \"eq_band_6_r:Gain\" 0 \
            \"eq_band_7_l:Gain\" 0 \"eq_band_7_r:Gain\" 0 \
            \"eq_band_8_l:Gain\" 0 \"eq_band_8_r:Gain\" 0 \
            \"eq_band_9_l:Gain\" 0 \"eq_band_9_r:Gain\" 0 \
            \"eq_band_10_l:Gain\" 0 \"eq_band_10_r:Gain\" 0 \
          ] }" >/dev/null 2>&1 || true
        fi
      fi
    fi
  fi
}

cmd="${1:-toggle}"
no_eq="${2:-}"

load_state

case "$cmd" in
  on)
    if [ "$cur_enabled" = "true" ]; then
      apply_preset_params
      echo "Karaoke is already active"
      exit 0
    fi
    set_mix 0.0 1.0
    apply_preset_params
    save_state true
    update_eq_preset "Karaoke"
    notify-send -a "Karaoke" -u low "Karaoke ON" 2>/dev/null || true
    echo "Karaoke ON"
    ;;

  off)
    if [ "$cur_enabled" = "true" ]; then
      set_mix 1.0 0.0
      save_state false
      update_eq_preset "Off"
      notify-send -a "Karaoke" -u low "Karaoke OFF" 2>/dev/null || true
      echo "Karaoke OFF"
    else
      exit 0
    fi
    ;;

  toggle|cycle)
    if [ "$cur_enabled" = "true" ]; then
      set_mix 1.0 0.0
      save_state false
      update_eq_preset "Off"
      notify-send -a "Karaoke" -u low "Karaoke OFF" 2>/dev/null || true
      echo "Karaoke OFF"
    else
      set_mix 0.0 1.0
      apply_preset_params
      save_state true
      update_eq_preset "Karaoke"
      notify-send -a "Karaoke" -u low "Karaoke ON" 2>/dev/null || true
      echo "Karaoke ON"
    fi
    ;;

  cycle_profile|cycle-profile|next_profile)
    cycle_profile
    ;;

  profile|preset|p)
    apply_profile "${2:-detail}"
    ;;

  status)
    echo "enabled=$cur_enabled"
    ;;

  *)
    exit 0
    ;;
esac
