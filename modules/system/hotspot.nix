{ pkgs, lib, user, ... }:
let
  ap = "ap0";
  subnet = "10.43.9";
  path = lib.makeBinPath (with pkgs; [ iw iproute2 coreutils gawk gnugrep gnused openssl hostapd ]);

  # Hostapd cannot pick its own channel: the card allows one channel for STA + AP,
  # so the AP copies the channel and width of the active Wi-Fi link.
  start = pkgs.writeShellScript "wifi-hotspot-start" ''
    set -eu
    export PATH=${path}
    # Repair owner and mode so the widget (group wifi-hotspot) can read and write the settings.
    chgrp wifi-hotspot /var/lib/wifi-hotspot /var/lib/wifi-hotspot/* 2>/dev/null || true
    chmod 0770 /var/lib/wifi-hotspot
    chmod 0660 /var/lib/wifi-hotspot/* 2>/dev/null || true
    sta=$(iw dev | awk '$1=="Interface"{i=$2} $1=="type"&&$2=="managed"{print i; exit}')
    [ -n "$sta" ] || { echo "no managed Wi-Fi interface" >&2; exit 1; }
    info=$(iw dev "$sta" info)
    freq=$(echo "$info" | awk '$1=="channel"{gsub(/[()]/,"",$3); print $3}')
    [ -n "$freq" ] || { echo "$sta is not connected; hotspot needs the channel of the active link" >&2; exit 1; }
    chan=$(echo "$info" | awk '$1=="channel"{print $2}')
    width=$(echo "$info" | sed -n 's/.*width: \([0-9]*\) MHz.*/\1/p')
    center=$(echo "$info" | sed -n 's/.*center1: \([0-9]*\) MHz.*/\1/p')
    phy=phy$(echo "$info" | awk '$1=="wiphy"{print $2}')
    usable() { iw phy "$phy" info | grep -E "\* $1(\.0)? MHz" | grep -qvE 'no IR|radar|disabled'; }
    # Normal AP on the client's channel when usable. Otherwise a P2P-GO, which the card
    # allows on a second channel, so the client never reconnects.
    aptype=__ap
    if ! usable "$freq"; then
      aptype=__p2pgo
      if usable 5180; then chan=36; freq=5180; width=40; center=5190
      else chan=6; freq=2437; width=20; center=2437; fi
    fi
    mac=$(cat /sys/class/net/$sta/address)
    apmac=$(printf '%02x%s' $(( 0x''${mac%%:*} | 2 )) "''${mac#??}")
    [ "$apmac" != "$mac" ] || apmac=$(printf '%02x%s' $(( 0x''${mac%%:*} ^ 4 )) "''${mac#??}")

    iw dev ${ap} del 2>/dev/null || true
    iw "$phy" interface add ${ap} type "$aptype" addr "$apmac"
    ip addr add ${subnet}.1/24 dev ${ap}

    pass=/var/lib/wifi-hotspot/passphrase
    [ -s $pass ] || { umask 007; echo 11111112 > $pass; }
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
  '';

  stop = pkgs.writeShellScript "wifi-hotspot-stop" ''
    ${pkgs.iw}/bin/iw dev ${ap} del 2>/dev/null || true
  '';
in
{
  environment.systemPackages = [ pkgs.hostapd pkgs.dnsmasq pkgs.qrencode ];

  networking.networkmanager.unmanaged = [ "interface-name:${ap}" ];

  # The NixOS wpa_supplicant module restarts wpa_supplicant whenever a wlan netdev is added
  # or removed, which dropped the client link when ap0 was created. Replace the pending RUN list for ap0 (plain = resets a list key) after 99-local.rules.
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/99-zz-hotspot-ap0.rules" ''
      ACTION=="add|remove", SUBSYSTEM=="net", KERNEL=="${ap}", RUN="${pkgs.coreutils}/bin/true"
    '')
  ];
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
      # Setup runs before the unit counts as started, so dnsmasq never races the ap0 creation.
      ExecStartPre = start;
      ExecStart = "${pkgs.hostapd}/bin/hostapd /run/wifi-hotspot/hostapd.conf";
      ExecStopPost = stop;
      # No StateDirectory: it resets /var/lib/wifi-hotspot to root:root and locks the widget out; tmpfiles owns it.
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
