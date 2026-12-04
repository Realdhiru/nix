{ config, pkgs, ... }:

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

  # On-demand malware scan of a file or folder (signatures cached in ~/.cache/clamav).
  virusScan = pkgs.writeShellScriptBin "virus-scan" ''
    set -eu
    [ $# -ge 1 ] || { echo "usage: virus-scan <file-or-folder>..." >&2; exit 2; }
    db="''${XDG_CACHE_HOME:-$HOME/.cache}/clamav"
    mkdir -p "$db"
    conf="$db/freshclam.conf"
    printf 'DatabaseDirectory %s\nDatabaseMirror database.clamav.net\n' "$db" > "$conf"
    if [ -z "$(find "$db" -name 'daily.c[lv]d' -mtime -1 2>/dev/null)" ]; then
      ${pkgs.clamav}/bin/freshclam --config-file="$conf" --quiet || echo "signature update failed; scanning with cached signatures" >&2
    fi
    # PUA detection off: cracks/emulators are flagged as "tools" and drown real threats.
    exec ${pkgs.clamav}/bin/clamscan --database="$db" -r -i --detect-pua=no --max-filesize=4000M --max-scansize=4000M "$@"
  '';
in
{
  home.packages = [ virusScan ];

  systemd.user.services.opensnitch-ui = {
    Unit = sessionUnit "OpenSnitch connection prompts";
    Service = {
      ExecStart = "${pkgs.opensnitch-ui}/bin/opensnitch-ui --background";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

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
