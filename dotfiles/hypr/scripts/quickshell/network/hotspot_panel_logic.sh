#!/usr/bin/env bash
# Status of the wifi-hotspot systemd unit (modules/system/hotspot.nix) as JSON for NetworkPopup.
# Device, block and name data come from hotspot_ctl.sh, the single source for hotspot settings.

AP=ap0
HERE="$(cd "$(dirname "$0")" && pwd)"

if ! systemctl cat wifi-hotspot.service &>/dev/null; then
    jq -nc '{present: false, power: "off", connected: null}'
    exit 0
fi

if [[ "$(systemctl is-active wifi-hotspot.service 2>/dev/null)" != "active" ]]; then
    jq -nc '{present: true, power: "off", connected: null}'
    exit 0
fi

INFO=$(iw dev "$AP" info 2>/dev/null)
FREQ=$(awk '$1=="channel"{gsub(/[()]/,"",$3); print $3; exit}' <<<"$INFO")
CHAN=$(awk '$1=="channel"{print $2; exit}' <<<"$INFO")
if [[ -n "$FREQ" ]]; then
    if (( FREQ >= 5925 )); then BAND="6 GHz"; elif (( FREQ >= 5000 )); then BAND="5 GHz"; else BAND="2.4 GHz"; fi
    BAND="$BAND (ch $CHAN)"
else
    BAND="Starting"
fi
IP=$(ip -4 -o addr show dev "$AP" 2>/dev/null | awk '{sub(/\/.*/,"",$4); print $4; exit}')
ST=$("$HERE/hotspot_ctl.sh" status 2>/dev/null)
[[ -z "$ST" ]] && ST='{"running":true,"ssid":"","password":"","clients":[],"blocked":[]}'

jq -nc --arg id "$AP" --arg icon $'\U000F0003' --arg ip "${IP:-No IP}" --arg band "$BAND" \
    --argjson st "$ST" \
    '{present: true, power: "on", connected: {
        id: $id, name: $st.ssid, icon: $icon, ip: $ip, band: $band,
        clients: (($st.clients | length) | tostring),
        devices: $st.clients, blocked: $st.blocked, password: $st.password
    }}'
