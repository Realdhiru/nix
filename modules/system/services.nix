{ pkgs, lib, user, ... }:
{
  networking.firewall = {
    enable = true;
    # NetworkManager shared connections (Ethernet or USB sharing) create an interface at runtime
    # with no fixed name, so DHCP/DNS stay global rules. The Wi-Fi hotspot (ap0) has its own in hotspot.nix.
    allowedUDPPorts = [ 53 67 68 ];
    # Ephemeral UDP range for Chromecast/DIAL discovery replies and Cast mirroring streams.
    allowedUDPPortRanges = [ { from = 32768; to = 60999; } ];
  };

  security.apparmor.enable = true;


  # D-Bus implementation.
  services.dbus.implementation = "broker";

  # Journal size limit (prevents flush delays on boot)
  services.journald.settings.Journal = {
    SystemMaxUse = "100M";
    SystemMaxFileSize = "20M";
  };

  # Nix store maintenance.
  nix.settings.auto-optimise-store = true;
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # Audio realtime scheduling & PAM limits (prevents xruns/stutter during load)
  security.rtkit.enable = true;
  security.pam.loginLimits = [
    {
      domain = "@users";
      type = "-";
      item = "rtprio";
      value = "95";
    }
    {
      domain = "@users";
      type = "-";
      item = "memlock";
      value = "unlimited";
    }
    {
      domain = "@users";
      type = "-";
      item = "nice";
      value = "-19";
    }
  ];

  # Hyprlock PAM session verification & instant authentication (<20ms)
  security.pam.services.hyprlock = {};
  programs.hyprlock.enable = true;
  # programs.hyprland ships its own hypridle unit whose PATH drop-in overrides the home-manager one;
  # without bash there, lock_cmd and the dim/DPMS hooks fail with "env: bash: No such file".
  systemd.user.services.hypridle.path = with pkgs; [
    bash coreutils findutils gnugrep gnused gawk util-linux jq brightnessctl grim libnotify bluez curl glib
  ];

  # D-Bus thumbnailer service for low-priority asynchronous thumbnail caching
  services.tumbler.enable = true;

  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
  };

  systemd.user.services.pipewire.wants = [ "pipewire-pulse.service" ];

  # Bluetooth.
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = false;
    settings = {
      General = {
        Experimental = true;
      };
    };
  };
  services.blueman.enable = true;

  # Disable idle background daemons; blueman-manager remains available on-demand
  systemd.user.services = {
    blueman-applet.enable = false;
    gvfs-afc-volume-monitor.enable = false;
    gvfs-goa-volume-monitor.enable = false;
    gvfs-gphoto2-volume-monitor.enable = false;
  };

  # File manager integration.
  services.gvfs.enable = true;


  # Decouple local user sessions & display manager from network initialization
  systemd.services.systemd-user-sessions.after =
    lib.mkForce [ "remote-fs.target" "nss-user-lookup.target" ];

  # Printing.
  services.printing = {
    enable = true;
    drivers = with pkgs; [
      epson-escpr
    ];
  };

  # mDNS discovery (.local hostnames, printers, screencast receivers).
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # Screen recording.
  programs.gpu-screen-recorder.enable = true;

  # Wireless display / high-bitrate streaming for Moonlight clients (e.g. projector).
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = true;
  };

  # KDE Connect enabled (firewall/ports & packages available, manual launch only, zero autostart)
  programs.kdeconnect.enable = true;
  services.udev.packages = [ pkgs.kdePackages.kdeconnect-kde ];

  # Virtual input device support for KDE Connect digitizer / drawing tablet
  hardware.uinput.enable = true;
  # ydotool supplies a native uinput-backed pointer device for Hyprland binds.
  programs.ydotool.enable = true;
  services.udev.extraRules = ''
    KERNEL=="uinput", SUBSYSTEM=="misc", MODE="0660", TAG+="uaccess", OPTIONS+="static_node=uinput"
    ACTION=="change", SUBSYSTEM=="power_supply", ATTR{online}=="*", RUN+="${pkgs.systemd}/bin/systemctl --no-block --user -M ${user.username}@ restart hypr-refresh-rate.timer"
  '';

  # Power management.
  services.upower = {
    enable = true;
    usePercentageForPolicy = true;
    percentageLow = 15;
    percentageCritical = 8;
    percentageAction = 3;
    criticalPowerAction = "Hibernate";
  };

  # Removable drives & UDisks2 NTFS mount options (allows user ownership and dirty bit recovery)
  services.udisks2.enable = true;
  environment.etc."udisks2/mount_options.conf".text = ''
    [defaults]
    ntfs_defaults=uid=$UID,gid=$GID,rw
    ntfs_allow=uid=$UID,gid=$GID,umask,dmask,fmask,locale,norecover,nocase,windows_names,compression,nocompression,nocache,force,rw,remove_hiberfile
  '';

  # Desktop settings.
  programs.dconf.enable = true;

  # Authentication and mount permissions.
  security.polkit = {
    enable = true;

    extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (
          (action.id == "org.freedesktop.udisks2.filesystem-mount" ||
           action.id == "org.freedesktop.udisks2.filesystem-mount-system" ||
           action.id == "org.freedesktop.udisks2.filesystem-unmount-others" ||
           action.id == "org.freedesktop.udisks2.eject-media" ||
           action.id == "org.freedesktop.udisks2.power-off-drive" ||
           action.id == "org.freedesktop.udisks2.power-off-drive-system") &&
          subject.isInGroup("wheel")
        ) {
          return polkit.Result.YES;
        }
      });
    '';
  };

  # Systemd Manager timeouts for clean, instant shutdown and silent watchdog
  systemd.settings.Manager = {
    DefaultTimeoutStopSec = "5s";
    DefaultTimeoutAbortSec = "5s";
    RebootWatchdogSec = "0s";
  };

  # Polkit authentication agent.
  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit-gnome-authentication-agent-1";

    wantedBy = [ "hyprland-session.target" ];
    wants = [ "hyprland-session.target" ];
    after = [ "hyprland-session.target" ];
    partOf = [ "hyprland-session.target" ];

    serviceConfig = {
      Type = "simple";
      ExecStart =
        "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
      TimeoutStopSec = 10;
    };
  };

  # Wi-Fi discovery burst after boot: rescan every 5 s until 70 s of uptime, then the timer stops itself.
  # The check lives in the service because a rebuild restarts the timer long after boot.
  systemd.services.wifi-boot-scan = {
    description = "Wi-Fi rescan during the boot discovery window";
    path = [ pkgs.networkmanager pkgs.systemd pkgs.coreutils ];
    serviceConfig.Type = "oneshot";
    script = ''
      if [ "$(cut -d. -f1 /proc/uptime)" -ge 70 ]; then
        systemctl stop --no-block wifi-boot-scan.timer
        exit 0
      fi
      nmcli device wifi rescan
    '';
  };
  systemd.timers.wifi-boot-scan = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "10s";
      OnUnitActiveSec = "5s";
      AccuracySec = "1s";
      Unit = "wifi-boot-scan.service";
    };
  };

  services.logind = {
    settings.Login = {
      HandlePowerKey = "ignore";
      HandleLidSwitch = "ignore";
    };
  };

  # Declarative Desktop Portal & Camera/Screen Sharing support
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      hypr-kdeconnect-portal
    ];
    config = {
      common = {
        default = [ "hyprland" "gtk" ];
      };
      hyprland = {
        default = [ "hyprland" "gtk" ];
        "org.freedesktop.impl.portal.RemoteDesktop" = [ "hypr-kdeconnect" ];
      };
    };
  };

  # Hyprland session target (bound to graphical-session for Hyprland sessions only)
  systemd.user.targets.hyprland-session = {
    description = "Hyprland compositor session";
    documentation = [ "man:systemd.special(7)" ];
    bindsTo = [ "graphical-session.target" ];
    wants = [ "graphical-session.target" ];
    before = [ "graphical-session.target" ];
  };

  # greetd console display manager with default tuigreet
  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        command = "${pkgs.tuigreet}/bin/tuigreet --time --time-format '%a %b %d  %I:%M %p' --battery --remember --remember-session --cmd start-hyprland";
        user = "greeter";
      };
    };
  };
  services.displayManager.defaultSession = "hyprland";
  # Home Manager activation gates systemd-user-sessions (login) by ~1 s; the
  # password prompt takes longer than that, so let login proceed without waiting.
  systemd.services."home-manager-${user.username}".before = lib.mkForce [ ];
}
