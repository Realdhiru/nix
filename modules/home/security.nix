{ pkgs, ... }:

let
  sessionUnit = description: {
    Description = description;
    PartOf = [ "graphical-session.target" ];
    After = [ "graphical-session.target" ];
  };

  # Notifies on failed sudo/login/polkit/lock-screen passwords (journal events, no polling).
  authAlerts = pkgs.writeShellScript "auth-alerts" ''
    ${pkgs.systemd}/bin/journalctl -f -n0 -o cat \
      -g 'authentication failure|incorrect password|FAILED (SU|LOGIN)|Failed password' 2>/dev/null |
    while IFS= read -r _; do
      ${pkgs.libnotify}/bin/notify-send -a "Security" -u critical "Failed password"
    done
  '';
in
{
  systemd.user.services.auth-alerts = {
    Unit = sessionUnit "Failed-password notifications";
    Service = {
      ExecStart = "${authAlerts}";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
