{ config, lib, pkgs, ... }:

let
  hyprScripts = "${config.xdg.configHome}/hypr/scripts";
  sessionUnit = description: {
    Description = description;
    PartOf = [ "graphical-session.target" ];
    After = [ "graphical-session.target" ];
  };
  # power.sh, hypridle hooks and the lid listener run with systemd's minimal PATH;
  # every tool they call must be listed here.
  hyprPath = lib.makeBinPath [
    pkgs.bash pkgs.coreutils pkgs.findutils pkgs.gnugrep pkgs.gnused pkgs.gawk
    pkgs.procps pkgs.util-linux pkgs.jq pkgs.brightnessctl pkgs.bluez pkgs.grim
    pkgs.hyprland pkgs.hyprlock pkgs.systemd pkgs.libnotify pkgs.glib
  ] + ":/run/wrappers/bin:/run/current-system/sw/bin";
in
{
  home.packages = [ pkgs.focustime ];

  # FocusTime daemon — one systemd lifecycle owner for the QuickShell widget.
  # It tracks the Hyprland active window, so it lives and dies with the session.
  systemd.user.services.focustime-daemon = {
    Unit = sessionUnit "Focus time tracking daemon (Hyprland active window)";
    Service = {
      ExecStart = "${pkgs.focustime}/bin/focus_daemon";
      Restart = "on-failure";
      RestartSec = 3;
      Environment = [
        "QS_STATE_FOCUSTIME=${config.desktop.stateDir}/focustime"
        "QS_RUN_FOCUSTIME=%t/quickshell/focustime"
        "PATH=/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin"
      ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Idle daemon (dim -> lock -> DPMS -> suspend). Supervised: if hypridle dies,
  # systemd restarts it instead of silently losing auto-lock and auto-suspend.
  # Reads ~/.config/hypr/hypridle.conf (out-of-store symlink to dotfiles/hypr).
  systemd.user.services.hypridle = {
    Unit = sessionUnit "Hyprland idle daemon";
    Service = {
      ExecStart = "${pkgs.hypridle}/bin/hypridle";
      Environment = [ "PATH=${hyprPath}" ];
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Lid events. logind keeps LidClosed updated even with HandleLidSwitch=ignore and
  # emits PropertiesChanged on every change, so this is event-driven (no polling).
  systemd.user.services.lid-switch = {
    Unit = sessionUnit "Lid close/open to power.sh";
    Service = {
      Environment = [ "PATH=${hyprPath}" ];
      ExecStart = pkgs.writeShellScript "lid-switch" ''
        gdbus monitor --system --dest org.freedesktop.login1 \
          --object-path /org/freedesktop/login1 |
        while IFS= read -r line; do
          case "$line" in
            *"'LidClosed': <true>"*) ${hyprScripts}/power.sh lid close ;;
            *"'LidClosed': <false>"*) ${hyprScripts}/power.sh lid open ;;
          esac
        done
      '';
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Pairing agent for the network popup: BlueZ needs a registered agent or pairing times out.
  # NoInputNoOutput accepts "Just Works" pairing; the agent lives as long as bluetoothctl's stdin stays open.
  systemd.user.services.bt-agent = {
    Unit = sessionUnit "Bluetooth pairing agent";
    Service = {
      ExecStart = "${pkgs.bash}/bin/bash -c '{ printf \"agent NoInputNoOutput\\ndefault-agent\\n\"; exec ${pkgs.coreutils}/bin/sleep infinity; } | ${pkgs.bluez}/bin/bluetoothctl >/dev/null'";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Battery drain sampler (power.sh battery-audit report). Samples only while
  # discharging; on AC it blocks on udev power_supply events (no polling).
  systemd.user.services.battery-audit = {
    Unit = sessionUnit "Battery drain sampler";
    Service = {
      ExecStart = "${hyprScripts}/battery_audit.sh daemon";
      Restart = "on-failure";
      RestartSec = 10;
      Environment = [ "PATH=/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
