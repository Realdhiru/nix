{ lib, pkgs, user, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/system/boot.nix
    ../../modules/system/users.nix
    ../../modules/system/services.nix
    ../../modules/system/hotspot.nix
    ../../modules/system/packages.nix
    ../../modules/system/fonts.nix
    ../../modules/system/power.nix
    ../../modules/system/gaming.nix
    ../../modules/system/security.nix
  ];

  # Host-specific Intel GPU early KMS (i915 fastboot is always on in current kernels;
  # the old i915.fastboot= parameter was removed and is rejected by the driver).
  boot.initrd.kernelModules = [ "i915" ];

  # Host-specific swapfile & hibernate resume device configuration
  swapDevices = [
    {
      device = "/swapfile";
      size = 16 * 1024;
    }
  ];
  boot.resumeDevice = "/dev/disk/by-uuid/d0a20f82-2287-41fd-b017-617b84e4d4b6";
  boot.kernelParams = [
    "i915.enable_fbc=1"
    "i915.enable_psr=0"
    "resume_offset=39880704"
    # Webcam drops off USB when streaming starts; test: disable USB link power management (LPM) for it.
    "usbcore.quirks=3277:0022:k"
  ];

  # Charge ceiling: asusd (below) owns the 80% end threshold on this ASUS host and
  # re-applies it after hibernate/resume. TLP writes the same 80% value
  # (modules/system/power.nix); ASUS firmware has no start threshold.

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      intel-vaapi-driver
      libvdpau-va-gl
    ];
  };

  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD";
    NIXOS_OZONE_WL = "1";
  };

  environment.variables.GSETTINGS_SCHEMA_DIR =
    "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas";

  programs.zsh.enable = true;
  networking.hostName = "NixOS";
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
  time.timeZone = user.timeZone;
  time.hardwareClockInLocalTime = user.hardwareClockInLocalTime;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.config.allowUnfree = true;
  programs.hyprland.enable = true;
  i18n.defaultLocale = user.locale;
  system.stateVersion = "25.11";

  # ASUS Linux daemon is enabled only to hold the 80% charge ceiling.
  # Firmware profile switching and EPP linking remain disabled so TLP is the
  # only profile writer.
  services.asusd.enable = true;
  systemd.services.asusd.restartIfChanged = false;
  systemd.services.asus-shutdown.restartIfChanged = false;
  environment.etc."asusd/asusd.ron" = {
    mode = "0644";
    text = ''
      (
          charge_control_end_threshold: 80,
          base_charge_control_end_threshold: 80,
          disable_nvidia_powerd_on_battery: true,
          ac_command: "",
          bat_command: "",
          platform_profile_linked_epp: false,
          platform_profile_on_battery: Balanced,
          change_platform_profile_on_battery: false,
          platform_profile_on_ac: Performance,
          change_platform_profile_on_ac: false,
          profile_quiet_epp: Power,
          profile_balanced_epp: BalancePerformance,
          profile_performance_epp: Performance,
          profile_quiet_fan_preset: Quiet,
          profile_balanced_fan_preset: Balanced,
          profile_performance_fan_preset: Performance,
          armoury_panel_profile_quiet: Quiet,
          armoury_panel_profile_balanced: Balanced,
          armoury_panel_profile_performance: Performance,
          ac_profile: Performance,
          bat_profile: Balanced,
          boot_sound: false,
          panel_od: false,
          mini_led_mode: false,
          animatrix_mode: Off,
          screenpad_brightness: 0,
      )
    '';
  };

  # ASUS Vivobook S15 OLED (K5504VA) brightness-key rebind after
  # critical-battery hybrid-sleep. Keep this host workaround local.
  systemd.services."systemd-hybrid-sleep".serviceConfig.ExecStartPost = [
    (pkgs.writeShellScript "asus-brightness-rebind" ''
      set -u
      d=/sys/bus/auxiliary/drivers/video
      if [ ! -d "$d" ]; then
        exit 0
      fi
      echo "asus-brightness-rebind: re-arming acpi.video_bus.0 after hybrid-sleep"
      echo acpi.video_bus.0 > "$d"/unbind 2>/dev/null || true
      echo acpi.video_bus.0 > "$d"/bind 2>/dev/null || true
    '')
  ];

  # The Raptor Lake Thunderbolt controllers are kept out of aggressive
  # runtime PM after observed USBSTS 0x401 resume failures.
  services.tlp.settings.RUNTIME_PM_DENYLIST = "00:0d.0 00:0d.3";

  # ASUS/ACPI lid switch uaccess is specific to this host's PNP0C0D path.
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "lid-uaccess-rule";
      destination = "/etc/udev/rules.d/70-lid-uaccess.rules";
      text = ''
        SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_PATH}=="pci-0000:00:1f.0-platform-PNP0C0D:01", ENV{ID_INPUT_SWITCH}=="1", TAG+="uaccess"
      '';
    })
  ];
}
