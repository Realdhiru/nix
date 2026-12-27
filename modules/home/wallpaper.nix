{ config, lib, pkgs, user, ... }:

let
  liveDir = user.desktop.liveDotfilesDir;
  wallpaperSrc =
    if liveDir != null then
      config.lib.file.mkOutOfStoreSymlink "${liveDir}/dotfiles/wallpaper"
    else
      ../../dotfiles/wallpaper;
in
{
  home.sessionVariables = {
    DEFAULT_WALLPAPER = "${../../dotfiles/wallpaper/starter/dark-nixos-snowflake-minimal.jpg}";
    WALLPAPER_DIR = "${config.home.homeDirectory}/${user.desktop.wallpaperDirectory}";
  };

  xdg.configFile."environment.d/wallpaper.conf".text =
    "DEFAULT_WALLPAPER=${../../dotfiles/wallpaper/starter/dark-nixos-snowflake-minimal.jpg}\nWALLPAPER_DIR=${config.home.homeDirectory}/${user.desktop.wallpaperDirectory}\n";

  xdg.configFile."wallpaper" = {
    source = wallpaperSrc;
    force = true;
  };

  # Seed starter wallpapers once for new users whose wallpaper DB is still empty.
  home.activation.seedStarterWallpapers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    db="${config.home.homeDirectory}/${user.desktop.wallpaperDirectory}/db"
    if [ ! -d "$db" ] || [ -z "$(ls -A "$db" 2>/dev/null)" ]; then
      mkdir -p "$db"
      cp -n ${../../dotfiles/wallpaper/starter}/* "$db/" 2>/dev/null || true
      chmod u+w "$db"/* 2>/dev/null || true
    fi
  '';

  systemd.user.services.awww-daemon = {
    Unit = {
      Description = "awww wallpaper daemon";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionPathExists = "!${config.desktop.stateDir}/modes/wallpaper_killed";
    };
    Service = {
      ExecStart = "${pkgs.awww}/bin/awww-daemon --no-cache --format argb";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  systemd.user.services."mpvpaper@" = {
    Unit = {
      Description = "mpvpaper video wallpaper for %i";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      EnvironmentFile = "%h/.local/state/mpvpaper/%i.env";
      ExecStart = "${pkgs.mpvpaper}/bin/mpvpaper -p -o \"no-audio --load-scripts=no --loop-file=inf --loop-playlist=inf --hwdec=auto-safe --panscan=1.0 --input-ipc-server=%t/mpvpaper-%i.sock\" %i \${WALLPAPER_VIDEO}";
      # Caps playback at 10 fps on battery (see backend/video_fps.sh).
      ExecStartPost = "${pkgs.bash}/bin/bash ${config.xdg.configHome}/wallpaper/backend/video_fps.sh wait %i";
      Environment = [ "PATH=${lib.makeBinPath [ pkgs.socat pkgs.inotify-tools pkgs.coreutils ]}" ];
      Restart = "on-failure";
      # Started from wallpaper.sh during session bring-up; give the compositor
      # socket time to appear instead of burning the 5-in-10s start limit.
      RestartSec = 1;
    };
  };
}
