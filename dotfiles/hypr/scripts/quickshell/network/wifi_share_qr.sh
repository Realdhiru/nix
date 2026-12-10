#!/usr/bin/env bash
# Writes a join QR code (SVG) for a saved Wi-Fi profile and prints its path.
#   wifi_share_qr.sh <profile> <fg RRGGBB> <bg RRGGBB or RRGGBBAA>
# The password is read from NetworkManager on demand and only ends up inside the QR file.
set -u
umask 077

profile=${1:-}; fg=${2:-000000}; bg=${3:-ffffff}
fail() { printf '%s\n' "$*" >&2; exit 1; }
unesc() { sed -e 's/\\\(.\)/\1/g'; }
esc() { printf '%s' "$1" | sed -e 's/[\;,:"]/\\&/g'; }

[ -n "$profile" ] || fail "no network"
command -v qrencode >/dev/null || fail "qrencode is not installed"
[[ "$fg" =~ ^[0-9a-fA-F]{6}$ && "$bg" =~ ^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$ ]] || fail "bad colour"

ssid=$(nmcli -g 802-11-wireless.ssid connection show id "$profile" 2>/dev/null | unesc)
[ -n "$ssid" ] || fail "unknown network"

case "$(nmcli -g 802-11-wireless-security.key-mgmt connection show id "$profile" 2>/dev/null)" in
    "")      type=nopass ;;
    wpa-psk) type=WPA ;;
    sae)     type=SAE ;;
    *)       fail "this network type cannot be shared" ;;
esac

payload="WIFI:T:$type;S:$(esc "$ssid");"
if [ "$type" != nopass ]; then
    pass=$(nmcli -s -g 802-11-wireless-security.psk connection show id "$profile" 2>/dev/null | unesc)
    [ -n "$pass" ] || fail "password is not available"
    payload+="P:$(esc "$pass");"
fi
payload+=";"

out=${XDG_RUNTIME_DIR:-/tmp}/wifi-share-qr.svg
qrencode -t SVG -m 2 -s 8 --foreground="$fg" --background="$bg" -o "$out" "$payload" || fail "could not make the QR code"
echo "$out"
