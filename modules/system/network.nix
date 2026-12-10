{ lib, pkgs, ... }:

{
  networking.networkmanager = {
    enable = true;
    settings = {
      connectivity = {
        uri = "http://connectivity-check.ubuntu.com/check_network_status.txt";
        interval = 300;
      };
      connection = {
        "wifi.powersave" = 3;
      };
      device = {
        "wifi.scan-rand-mac-address" = "no";
      };
    };
    dispatcherScripts = [
      {
        source = pkgs.writeShellScript "wifi-failover" ''
          # On lost/limited connectivity of an *established* Wi-Fi link, make ONE
          # attempt to hop to the strongest other saved network that is visible
          # (cached scan only). Every attempt, failed or not, starts a 120 s
          # cooldown: a failed hop makes NM reconnect the old network, whose
          # connectivity check briefly reads LIMITED again, and without the
          # cooldown that re-triggers this script in a tight reconnect loop.
          PATH=${lib.makeBinPath [ pkgs.networkmanager pkgs.gawk pkgs.coreutils ]}

          # Two triggers: a connectivity change to PORTAL/LIMITED/NONE, and a Wi-Fi connection
          # coming up. On "up" the connection must prove internet (check reads FULL) or it is
          # dropped and the next saved network is tried.
          case "$2" in
            up)
              [ "$(nmcli -g GENERAL.TYPE device show "$1" 2>/dev/null)" = wifi ] || exit 0
              [ "$(nmcli -w 8 networking connectivity check 2>/dev/null)" = full ] && exit 0
              ;;
            connectivity-change)
              case "$CONNECTIVITY_STATE" in
                PORTAL|LIMITED|NONE) ;;
                *) exit 0 ;;
              esac
              ;;
            *) exit 0 ;;
          esac

          LOCK_DIR=/run/nm-wifi-failover
          mkdir -p "$LOCK_DIR"
          STAMP_FILE="$LOCK_DIR/last_attempt"
          NOW=$(date +%s)
          LAST=$(cat "$STAMP_FILE" 2>/dev/null || echo 0)
          [ $((NOW - LAST)) -ge 120 ] || exit 0

          WIFI_IFACE=$(nmcli -t -f DEVICE,TYPE device status | awk -F: '$2=="wifi"{print $1; exit}')
          [ -n "$WIFI_IFACE" ] || exit 0
          # Only act on a fully activated link; mid-connection checks are transient.
          case "$(nmcli -g GENERAL.STATE device show "$WIFI_IFACE" 2>/dev/null)" in
            100*) ;;
            *) exit 0 ;;
          esac
          CURRENT_CON=$(nmcli -g GENERAL.CONNECTION device show "$WIFI_IFACE" 2>/dev/null | head -n1)
          CURRENT_SSID=$(nmcli -g 802-11-wireless.ssid connection show "$CURRENT_CON" 2>/dev/null | head -n1)

          # Saved Wi-Fi profiles as "ssid<TAB>profile-name" (names/SSIDs may contain spaces).
          SAVED=$(nmcli -t -f NAME,TYPE connection show | awk -F: '$2=="802-11-wireless"{print $1}' |
            while IFS= read -r name; do
              ssid=$(nmcli -g 802-11-wireless.ssid connection show "$name" 2>/dev/null | head -n1)
              [ -n "$ssid" ] && [ "$ssid" != "$CURRENT_SSID" ] && printf '%s\t%s\n' "$ssid" "$name"
            done)
          [ -n "$SAVED" ] || exit 0

          # Visible saved networks, strongest first. -g escapes ':' in SSIDs as '\:'.
          CANDIDATES=$(nmcli -g SIGNAL,SSID device wifi list --rescan no 2>/dev/null | sort -t: -k1,1 -nr |
            while IFS= read -r line; do
              ssid=''${line#*:}
              ssid=''${ssid//\\:/:}
              [ -n "$ssid" ] || continue
              printf '%s\n' "$SAVED" | awk -F'\t' -v s="$ssid" '$1==s {print $2; exit}'
            done)
          [ -n "$CANDIDATES" ] || exit 0

          # Try candidates strongest first; keep the first one whose connectivity check
          # reports FULL. If none does, return to the original network.
          echo "$NOW" > "$STAMP_FILE"
          while IFS= read -r cand; do
            [ -n "$cand" ] || continue
            if nmcli -w 8 connection up "$cand" >/dev/null 2>&1 &&
               [ "$(nmcli -w 8 networking connectivity check 2>/dev/null)" = full ]; then
              exit 0
            fi
          done <<< "$CANDIDATES"
          [ -n "$CURRENT_CON" ] && nmcli -w 15 connection up "$CURRENT_CON" >/dev/null 2>&1
        '';
        type = "basic";
      }
    ];
  };
  systemd.services.NetworkManager-wait-online.enable = false;
}
