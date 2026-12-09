{ pkgs, lib, user, ... }:
let
  ap = "ap0";
  subnet = "10.43.9";
  path = lib.makeBinPath (with pkgs; [ iw iproute2 coreutils gawk gnugrep gnused openssl hostapd networkmanager ]);

  # Hostapd cannot pick its own channel: the card allows one channel for STA + AP,
  # so the AP copies the channel and width of the active Wi-Fi link.
  start = pkgs.writeShellScript "wifi-hotspot-start" ''
    set -eu
    export PATH=${path}
    sta=$(iw dev | awk '$1=="Interface"{i=$2} $1=="type"&&$2=="managed"{print i; exit}')
    [ -n "$sta" ] || { echo "no managed Wi-Fi interface" >&2; exit 1; }
    info=$(iw dev "$sta" info)
    freq=$(echo "$info" | awk '$1=="channel"{gsub(/[()]/,"",$3); print $3}')
    [ -n "$freq" ] || { echo "$sta is not connected; hotspot needs the channel of the active link" >&2; exit 1; }
    chan=$(echo "$info" | awk '$1=="channel"{print $2}')
    width=$(echo "$info" | sed -n 's/.*width: \([0-9]*\) MHz.*/\1/p')
    center=$(echo "$info" | sed -n 's/.*center1: \([0-9]*\) MHz.*/\1/p')
    phy=phy$(echo "$info" | awk '$1=="wiphy"{print $2}')
    usable() { iw phy "$phy" info | grep -E "\* $1 MHz" | grep -qvE 'no IR|radar|disabled'; }
    # The card has one channel for client + AP and DFS/no-IR channels cannot host an AP:
    # move the client to the strongest usable access point of the same network (temporary).
    if ! usable "$freq"; then
      ssid_sta=$(echo "$info" | sed -n 's/^[[:space:]]*ssid //p')
      con=$(nmcli -t -f NAME,DEVICE con show --active | awk -F: -v d="$sta" '$2==d{print $1; exit}')
      best=$(nmcli -t -e no -f BSSID,FREQ,SIGNAL,SSID dev wifi list ifname "$sta" --rescan no |
        awk -v s="$ssid_sta" '{b=substr($0,1,17); r=substr($0,19); if (match(r,/^[0-9]+ MHz:[0-9]+:/)) { split(substr(r,1,RLENGTH),f,/[ :]+/); if (substr(r,RLENGTH+1)==s) print f[3], f[1], b } }' | sort -rn | while read -r sig fq bs; do
            if usable "$fq"; then echo "$bs"; break; fi
          done)
      [ -n "$best" ] && [ -n "$con" ] || { echo "channel $chan ($freq MHz) cannot host an access point and no usable access point of $ssid_sta was found" >&2; exit 1; }
      nmcli con up id "$con" ifname "$sta" ap "$best" >&2 || exit 1
      info=$(iw dev "$sta" info)
      freq=$(echo "$info" | awk '$1=="channel"{gsub(/[()]/,"",$3); print $3}')
      chan=$(echo "$info" | awk '$1=="channel"{print $2}')
      width=$(echo "$info" | sed -n 's/.*width: \([0-9]*\) MHz.*/\1/p')
      center=$(echo "$info" | sed -n 's/.*center1: \([0-9]*\) MHz.*/\1/p')
    fi
    mac=$(cat /sys/class/net/$sta/address)
    apmac=$(printf '%02x%s' $(( 0x''${mac%%:*} | 2 )) "''${mac#??}")
    [ "$apmac" != "$mac" ] || apmac=$(printf '%02x%s' $(( 0x''${mac%%:*} ^ 4 )) "''${mac#??}")

    iw dev ${ap} del 2>/dev/null || true
    iw "$phy" interface add ${ap} type __ap addr "$apmac"
    ip addr add ${subnet}.1/24 dev ${ap}

    pass=/var/lib/wifi-hotspot/passphrase
    [ -s $pass ] || { umask 077; openssl rand -hex 6 > $pass; }
    if [ "$freq" -ge 5000 ]; then mode=a; else mode=g; fi
    ht=""; vht=""
    if [ "$width" -ge 40 ]; then
      if [ "$center" -gt "$freq" ]; then ht="[HT40+]"; else ht="[HT40-]"; fi
    fi
    if [ "$mode" = a ] && [ "$width" -ge 80 ]; then
      vht="ieee80211ac=1
    vht_oper_chwidth=1
    vht_oper_centr_freq_seg0_idx=$(( (center - 5000) / 5 ))"
    fi
    mkdir -p /run/wifi-hotspot/ctrl
    cat > /run/wifi-hotspot/hostapd.conf <<CONF
    interface=${ap}
    driver=nl80211
    ssid=$(cat /var/lib/wifi-hotspot/ssid 2>/dev/null || cat /proc/sys/kernel/hostname)
    ctrl_interface=/run/wifi-hotspot/ctrl
    ctrl_interface_group=wifi-hotspot
    macaddr_acl=0
    deny_mac_file=/var/lib/wifi-hotspot/deny
    hw_mode=$mode
    channel=$chan
    ieee80211n=1
    ht_capab=$ht
    $vht
    wpa=2
    wpa_key_mgmt=WPA-PSK
    rsn_pairwise=CCMP
    wpa_passphrase=$(cat $pass)
    CONF
    sed -i 's/^ *//' /run/wifi-hotspot/hostapd.conf
    exec hostapd /run/wifi-hotspot/hostapd.conf
  '';

  stop = pkgs.writeShellScript "wifi-hotspot-stop" ''
    ${pkgs.iw}/bin/iw dev ${ap} del 2>/dev/null || true
  '';
in
{
  environment.systemPackages = [ pkgs.hostapd pkgs.dnsmasq ];

  networking.networkmanager.unmanaged = [ "interface-name:${ap}" ];
  networking.nat = {
    enable = true;
    internalIPs = [ "${subnet}.0/24" ];
  };
  networking.firewall.interfaces.${ap} = {
    allowedUDPPorts = [ 53 67 ];
    allowedTCPPorts = [ 53 ];
  };

  # Hotspot settings. Members of the wifi-hotspot group can change them from the
  # hotspot widget; the file is created once and then kept, so edits survive rebuilds.
  users.groups.wifi-hotspot = { };
  users.users.${user.username}.extraGroups = [ "wifi-hotspot" ];
  systemd.tmpfiles.rules = [
    "d /var/lib/wifi-hotspot 0770 root wifi-hotspot -"
    "f /var/lib/wifi-hotspot/passphrase 0660 root wifi-hotspot - 11111112"
    "f /var/lib/wifi-hotspot/ssid 0660 root wifi-hotspot - NixOS"
    "f /var/lib/wifi-hotspot/deny 0660 root wifi-hotspot -"
    # z: apply owner and mode to files that already exist (created before this change).
    "z /var/lib/wifi-hotspot 0770 root wifi-hotspot -"
    "z /var/lib/wifi-hotspot/passphrase 0660 root wifi-hotspot -"
    "z /var/lib/wifi-hotspot/ssid 0660 root wifi-hotspot -"
    "z /var/lib/wifi-hotspot/deny 0660 root wifi-hotspot -"
  ];

  # Lets the network widget start and stop the hotspot without a password prompt.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          (action.lookup("unit") == "wifi-hotspot.service" ||
           action.lookup("unit") == "wifi-hotspot-dhcp.service") &&
          subject.isInGroup("wheel")) {
        return polkit.Result.YES;
      }
    });
  '';

  # SSID is the hostname. Toggle from the network widget or: systemctl start wifi-hotspot.
  systemd.services.wifi-hotspot = {
    description = "Wi-Fi hotspot on virtual AP interface";
    wants = [ "wifi-hotspot-dhcp.service" ];
    serviceConfig = {
      ExecStart = start;
      ExecStopPost = stop;
      StateDirectory = "wifi-hotspot";
      StateDirectoryMode = "0770";
      RuntimeDirectory = "wifi-hotspot";
    };
  };
  systemd.services.wifi-hotspot-dhcp = {
    description = "DHCP and DNS for the Wi-Fi hotspot";
    bindsTo = [ "wifi-hotspot.service" ];
    after = [ "wifi-hotspot.service" ];
    serviceConfig = {
      ExecStart = lib.concatStringsSep " " [
        "${pkgs.dnsmasq}/bin/dnsmasq" "-k" "--conf-file=/dev/null" "--interface=${ap}"
        "--bind-interfaces" "--except-interface=lo"
        "--dhcp-range=${subnet}.10,${subnet}.100,12h" "--dhcp-option=3,${subnet}.1"
        "--dhcp-option=6,${subnet}.1" "--no-hosts" "--pid-file="
      ];
      Restart = "on-failure";
    };
  };
}
