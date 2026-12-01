#!/usr/bin/env bash
# karaoke [on|off|toggle|cycle|cycle_profile|profile|sync-preset|status]
set -euo pipefail

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
exec 201>"${RUNTIME_DIR}/karaoke.lock"
flock -w 5 201 || { echo "karaoke: operation lock timed out" >&2; exit 1; }

DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_DIR="${DESKTOP_STATE_DIR}/audio"
KARAOKE_STATE="${STATE_DIR}/karaoke.json"
KARAOKE_LVL_FILE="${STATE_DIR}/karaoke_level.txt"
EQ_DIR="${QS_STATE_MUSIC:-${DESKTOP_STATE_DIR}/quickshell/music}"
EQ_STATE="${EQ_DIR}/eq_state.json"
EQ_LOCK_DIR="${QS_RUN_MUSIC:-${RUNTIME_DIR}/quickshell/music}"
EQ_LOCK="${EQ_LOCK_DIR}/equalizer.lock"
mkdir -p "$STATE_DIR" "$EQ_DIR" "$EQ_LOCK_DIR"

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
  jq -n -c --argjson en "$en" '{"enabled": $en}' > "$tmp" 2>/dev/null && mv -f "$tmp" "$KARAOKE_STATE"
}

read_level() {
  local kl=1
  if [ -f "$KARAOKE_LVL_FILE" ]; then
    kl=$(cat "$KARAOKE_LVL_FILE" 2>/dev/null || echo "1")
  fi
  case "$kl" in
    1|2|3) echo "$kl" ;;
    *)     echo "1" ;;
  esac
}

# Resolve profile level into: num|depth|cutoff|air|reverb|notif|msg|b1 b2 ... b10
resolve_profile_spec() {
  case "${1:-1}" in
    2|stage|balanced)
      echo "2|0.96|110.0|0.08|2.0|Karaoke: 2/3 (Balanced)|Karaoke Level 2: Balanced|3 3 2 1 0 0 1 2 2 2" ;;
    3|kill|deep)
      echo "3|0.995|70.0|0.02|6.0|Karaoke: 3/3 (Max)|Karaoke Level 3: Max|3 3 2 0 -2 -2 0 2 3 3" ;;
    1|detail|micro|*)
      echo "1|0.94|150.0|0.20|0.0|Karaoke: 1/3 (Mild)|Karaoke Level 1: Mild|2 2 1 0 0 1 3 4 3 3" ;;
  esac
}

set_mix() {
  local nid
  nid=$(get_eq_node_id)
  timeout 2 pw-cli s "$nid" Props "{ params = [ \"finalL:Gain 1\" $1 \"finalL:Gain 2\" $2 \"finalR:Gain 1\" $1 \"finalR:Gain 2\" $2 ] }" >/dev/null 2>&1 || true
}

build_band_params() {
  local i=1 out="" g
  for g in "$@"; do
    out="${out} \"eq_band_${i}_l:Gain\" ${g} \"eq_band_${i}_r:Gain\" ${g}"
    i=$((i + 1))
  done
  printf '%s' "$out"
}

write_eq_json() {
  local preset="$1"
  local kl="$2"
  shift 2
  local -a b=("$@")
  local _do_write
  _do_write() {
    local tmp="${EQ_STATE}.tmp.$$"
    jq -n -c \
      --argjson b1 "${b[0]}" --argjson b2 "${b[1]}" --argjson b3 "${b[2]}" \
      --argjson b4 "${b[3]}" --argjson b5 "${b[4]}" --argjson b6 "${b[5]}" \
      --argjson b7 "${b[6]}" --argjson b8 "${b[7]}" --argjson b9 "${b[8]}" \
      --argjson b10 "${b[9]}" --arg p "$preset" --argjson kl "$kl" \
      '{b1:$b1, b2:$b2, b3:$b3, b4:$b4, b5:$b5, b6:$b6, b7:$b7, b8:$b8, b9:$b9, b10:$b10, preset:$p, karaoke_level:$kl, pending:false}' \
      > "$tmp" 2>/dev/null && mv -f "$tmp" "$EQ_STATE"
  }

  if [ "${EQ_LOCK_HELD:-0}" = "1" ]; then
    _do_write
  else
    (
      flock -w 5 200 || exit 1
      _do_write
    ) 200>"$EQ_LOCK"
  fi
}

apply_profile() {
  local req="${1:-1}"
  case "$req" in
    1|detail|micro|2|stage|balanced|3|kill|deep) ;;
    *)
      echo "Usage: karaoke profile [1|detail|2|stage|3|kill]"
      return 0
      ;;
  esac

  local spec num depth cutoff air reverb notif msg bands_str
  spec=$(resolve_profile_spec "$req")
  IFS='|' read -r num depth cutoff air reverb notif msg bands_str <<< "$spec"
  local -a bands
  read -r -a bands <<< "$bands_str"

  local nid band_params
  nid=$(get_eq_node_id)
  set_mix 0.0 1.0
  save_state true

  band_params=$(build_band_params "${bands[@]}")
  timeout 2 pw-cli s "$nid" Props "{ params = [ \
    \"spectral_karaoke:Depth\" $depth \
    \"spectral_karaoke:Low Cutoff (Hz)\" $cutoff \
    \"spectral_karaoke:Air Depth\" $air \
    \"spectral_karaoke:Transient Protection\" 0.0 \
    \"spectral_karaoke:Release (ms)\" 40.0 \
    \"spectral_karaoke:Reverb Duck (dB)\" $reverb \
    $band_params \
  ] }" >/dev/null 2>&1 || true

  write_eq_json "Karaoke" "$num" "${bands[@]}"
  local lvl_tmp="${KARAOKE_LVL_FILE}.tmp.$$"
  printf '%s\n' "$num" > "$lvl_tmp" && mv -f "$lvl_tmp" "$KARAOKE_LVL_FILE"

  notify-send -a "Karaoke" -u low "$notif" 2>/dev/null || true
  echo "$msg"
}

cycle_profile() {
  local cur_lvl next_lvl=1
  cur_lvl=$(read_level)
  case "$cur_lvl" in
    1) next_lvl=2 ;;
    2) next_lvl=3 ;;
    3) next_lvl=1 ;;
  esac
  apply_profile "$next_lvl"
}

apply_preset_params() {
  apply_profile "$(read_level)"
}

update_eq_preset() {
  [ "${no_eq:-}" = "--no-eq" ] && return 0
  local p="$1"
  local kl spec num _d _c _a _r _n _m bands_str
  kl=$(read_level)

  if [ "$p" = "Karaoke" ]; then
    spec=$(resolve_profile_spec "$kl")
    IFS='|' read -r num _d _c _a _r _n _m bands_str <<< "$spec"
    local -a bands
    read -r -a bands <<< "$bands_str"
    write_eq_json "Karaoke" "$num" "${bands[@]}"
  elif [ "$p" = "Off" ] && [ -f "$EQ_STATE" ]; then
    local cur_p
    cur_p=$(jq -r '.preset // "Off"' "$EQ_STATE" 2>/dev/null || echo "Off")
    if [ "$cur_p" = "Karaoke" ]; then
      write_eq_json "Off" "$kl" 0 0 0 0 0 0 0 0 0 0
      local nid band_params
      nid=$(get_eq_node_id 2>/dev/null || true)
      if [ -n "$nid" ]; then
        band_params=$(build_band_params 0 0 0 0 0 0 0 0 0 0)
        pw-cli s "$nid" Props "{ params = [ $band_params ] }" >/dev/null 2>&1 || true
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

  sync-preset)
    update_eq_preset "Karaoke"
    ;;

  status)
    echo "enabled=$cur_enabled"
    ;;

  *)
    exit 0
    ;;
esac
