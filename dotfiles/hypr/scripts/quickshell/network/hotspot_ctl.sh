#!/usr/bin/env bash
# hotspot_ctl.sh -- read and change the Wi-Fi hotspot defined in modules/system/hotspot.nix.
#
#   status            JSON: running, ssid, password, clients, blocked
#   set-name <ssid>   1-32 bytes, applied by restarting the hotspot
#   set-pass <pass>   8-63 printable characters, applied by restarting the hotspot
#   kick <mac>        disconnect a device now
#   block <mac>       disconnect and refuse the device until unblocked
#   unblock <mac>     allow a blocked device again
#   new-pass          set a random 12 character password
#   qr <fg> <bg>      write a join QR code (SVG, colours as RRGGBB) and print its path
#
# Settings live in /var/lib/wifi-hotspot (group wifi-hotspot). hostapd is driven
# through its control socket, so no password prompt is needed.
set -u

STATE=/var/lib/wifi-hotspot
CTRL=/run/wifi-hotspot/ctrl
AP=ap0
UNIT=wifi-hotspot.service
LEASES=/var/lib/misc/dnsmasq.leases

fail() { printf '%s\n' "$*" >&2; exit 1; }
running() { [ "$(systemctl is-active "$UNIT" 2>/dev/null)" = active ]; }
ctl() { hostapd_cli -p "$CTRL" -i "$AP" "$@"; }
valid_mac() { [[ "$1" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]]; }
lower() { printf '%s' "$1" | tr 'A-F' 'a-f'; }

restart_if_running() {
    running || return 0
    systemctl restart "$UNIT" || fail "could not restart the hotspot"
}

status() {
    local ssid pass on macs clients_json blocked_json mac ip name line band
    ssid=$(cat "$STATE/ssid" 2>/dev/null)
    [ -n "$ssid" ] || ssid=$(cat /proc/sys/kernel/hostname)
    pass=$(cat "$STATE/passphrase" 2>/dev/null)
    on=false
    running && on=true

    macs=""
    if $on; then
        macs=$(ctl all_sta 2>/dev/null | awk '/^([0-9a-fA-F][0-9a-fA-F]:){5}[0-9a-fA-F][0-9a-fA-F]$/ {print $1}')
    fi

    clients_json="[]"
    while IFS= read -r mac; do
        [ -n "$mac" ] || continue
        mac=$(lower "$mac")
        ip=$(ip -4 neigh show dev "$AP" 2>/dev/null | awk -v m="$mac" 'tolower($0) ~ m {print $1; exit}')
        name=""
        if [ -r "$LEASES" ]; then
            name=$(awk -v m="$mac" 'tolower($2) == m && $4 != "*" {print $4; exit}' "$LEASES")
        fi
        clients_json=$(jq -c --arg mac "$mac" --arg ip "${ip:-}" --arg name "${name:-}" \
            '. + [{mac: $mac, ip: $ip, name: $name}]' <<<"$clients_json")
    done <<<"$macs"

    blocked_json="[]"
    if [ -r "$STATE/deny" ]; then
        while IFS= read -r line; do
            valid_mac "$line" || continue
            blocked_json=$(jq -c --arg mac "$(lower "$line")" '. + [$mac]' <<<"$blocked_json")
        done < "$STATE/deny"
    fi

    ip="" band=""
    if $on; then
        ip=$(ip -4 -o addr show dev "$AP" 2>/dev/null | awk '{sub(/\/.*/,"",$4); print $4; exit}')
        band=$(iw dev "$AP" info 2>/dev/null | awk '$1=="channel"{f=$3; gsub(/[()]/,"",f); b=(f>=5925)?"6 GHz":(f>=5000)?"5 GHz":"2.4 GHz"; print b " · ch " $2; exit}')
    fi

    jq -nc --argjson on "$on" --arg ssid "$ssid" --arg pass "$pass" --arg ip "$ip" --arg band "$band" \
        --argjson clients "$clients_json" --argjson blocked "$blocked_json" \
        '{running: $on, ssid: $ssid, password: $pass, ip: $ip, band: $band, clients: $clients, blocked: $blocked}'
}

set_name() {
    local name=$1 bytes
    bytes=$(printf '%s' "$name" | wc -c)
    [ "$bytes" -ge 1 ] && [ "$bytes" -le 32 ] || fail "network name must be 1 to 32 bytes"
    printf '%s\n' "$name" > "$STATE/ssid" || fail "could not save the network name"
    restart_if_running
    echo ok
}

set_pass() {
    local pass=$1 len
    len=${#pass}
    [ "$len" -ge 8 ] && [ "$len" -le 63 ] || fail "password must be 8 to 63 characters"
    [[ "$pass" =~ ^[[:print:]]+$ ]] || fail "password has unsupported characters"
    printf '%s\n' "$pass" > "$STATE/passphrase" || fail "could not save the password"
    restart_if_running
    echo ok
}

new_pass() {
    local pass
    pass=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
    [ "${#pass}" -eq 12 ] || fail "could not generate a password"
    set_pass "$pass"
}

kick() {
    local mac; mac=$(lower "$1")
    valid_mac "$mac" || fail "not a MAC address"
    running || fail "hotspot is off"
    ctl deauthenticate "$mac" | grep -q '^OK' || fail "device could not be disconnected"
    echo ok
}

block() {
    local mac; mac=$(lower "$1")
    valid_mac "$mac" || fail "not a MAC address"
    if ! grep -qi "^$mac$" "$STATE/deny" 2>/dev/null; then
        printf '%s\n' "$mac" >> "$STATE/deny" || fail "could not save the block list"
    fi
    if running; then
        ctl deny_acl_add_mac "$mac" >/dev/null 2>&1 || true
        ctl deauthenticate "$mac" >/dev/null 2>&1 || true
    fi
    echo ok
}

unblock() {
    local mac; mac=$(lower "$1")
    valid_mac "$mac" || fail "not a MAC address"
    if [ -f "$STATE/deny" ]; then
        grep -vi "^$mac$" "$STATE/deny" > "$STATE/deny.new" && mv -f "$STATE/deny.new" "$STATE/deny"
    fi
    running && ctl deny_acl_del_mac "$mac" >/dev/null 2>&1 || true
    echo ok
}

qr() {
    local fg=${1:-000000} bg=${2:-ffffff} ssid pass out
    umask 077
    ssid=$(cat "$STATE/ssid" 2>/dev/null); [ -n "$ssid" ] || ssid=$(cat /proc/sys/kernel/hostname)
    pass=$(cat "$STATE/passphrase" 2>/dev/null)
    [ -n "$pass" ] || fail "no password set"
    command -v qrencode >/dev/null || fail "qrencode is not installed"
    [[ "$fg" =~ ^[0-9a-fA-F]{6}$ && "$bg" =~ ^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$ ]] || fail "bad colour"
    out=${XDG_RUNTIME_DIR:-/tmp}/hotspot-qr.svg
    esc() { printf '%s' "$1" | sed -e 's/[\\;,:"]/\\&/g'; }
    qrencode -t SVG -m 2 -s 8 --foreground="$fg" --background="$bg" -o "$out" \
        "WIFI:T:WPA;S:$(esc "$ssid");P:$(esc "$pass");;" || fail "could not make the QR code"
    echo "$out"
}

case "${1:-status}" in
    status) status ;;
    set-name) set_name "${2:-}" ;;
    set-pass) set_pass "${2:-}" ;;
    kick) kick "${2:-}" ;;
    block) block "${2:-}" ;;
    unblock) unblock "${2:-}" ;;
    new-pass) new_pass ;;
    qr) qr "${2:-}" "${3:-}" ;;
    *) fail "usage: hotspot_ctl.sh {status|set-name|set-pass|kick|block|unblock|new-pass|qr} [arg]" ;;
esac
