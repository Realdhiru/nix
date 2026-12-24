{ config, lib, osConfig, pkgs, user, ... }:

{
  imports = [
    ./audio.nix
    ./desktop-state.nix
    ./monitors.nix
    ./quickshell.nix
    ./security.nix
    ./shell.nix
    ./spicetify.nix
    ./theme.nix
    ./wallpaper.nix
  ];

  home.sessionVariables.NIX_CONFIG_DIR = "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}";
  home.sessionVariables.NIX_CONFIG_HOST = lib.mkIf (osConfig.desktop.flakeHost != null) osConfig.desktop.flakeHost;
  home.sessionVariables.TERMINAL = user.desktop.terminal;
  home.sessionVariables.BROWSER = user.desktop.browser;
  home.sessionVariables.EDITOR = user.desktop.editor;
  # Terminal tools (git commit, sudoedit, crontab) need an editor that blocks
  # until the file is closed; gram returns immediately without --wait.
  home.sessionVariables.VISUAL = "${user.desktop.editor} --wait";
  home.sessionVariables.FILEMANAGER = user.desktop.fileManager;
  home.sessionVariables.HYPR_KEYBOARD_LAYOUT = user.keyboard.layout;
  home.sessionVariables.HYPR_KEYBOARD_OPTIONS = user.keyboard.options;

  # Brave GPU/VA-API flags and the OnlyOffice system titlebar are baked into the
  # packages (modules/system/packages.nix) so launcher starts get them too.
  # Brave's detached download-bubble popup mis-anchors on Wayland; turn its
  # partial view off once per login, before Brave can have the profile open.
  # Energy Saver is set to "on when unplugged" (state 2) only while it was never chosen,
  # so a later choice in Brave's settings is kept.
  systemd.user.services.brave-prefs = {
    Unit = {
      Description = "Set Brave preferences (download bubble, Energy Saver)";
      ConditionPathIsDirectory = "%h/.config/BraveSoftware/Brave-Browser";
    };
    Service = {
      Type = "oneshot";
      ExecStart = toString (pkgs.writeShellScript "brave-prefs" ''
        ${pkgs.procps}/bin/pgrep -x brave >/dev/null && exit 0
        for pref in "$HOME/.config/BraveSoftware/Brave-Browser/"*/Preferences; do
          [ -f "$pref" ] || continue
          ${pkgs.jq}/bin/jq -e '.download_bubble.partial_view_enabled != false' "$pref" >/dev/null 2>&1 || continue
          tmp="$pref.tmp.$$"
          ${pkgs.jq}/bin/jq '.download_bubble.partial_view_enabled = false' "$pref" > "$tmp" && mv -f "$tmp" "$pref"
        done
        local_state="$HOME/.config/BraveSoftware/Brave-Browser/Local State"
        if [ -f "$local_state" ] && ${pkgs.jq}/bin/jq -e '.performance_tuning.battery_saver_mode.state == null' "$local_state" >/dev/null 2>&1; then
          tmp="$local_state.tmp.$$"
          ${pkgs.jq}/bin/jq '.performance_tuning.battery_saver_mode.state = 2' "$local_state" > "$tmp" && mv -f "$tmp" "$local_state"
        fi
      '');
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Clean stale Chromium/Electron SingletonLock files from crashes once per login.
  # Only removes locks belonging to this hostname whose PID is gone (cross-host
  # locks are left to kdialog's interactive unlock prompt to stay NFS-safe).
  systemd.user.services.browser-stale-locks = {
    Unit = {
      Description = "Remove dead-PID Chromium/Electron profile locks";
      ConditionPathIsDirectory = "%h/.config";
    };
    Service = {
      Type = "oneshot";
      ExecStart = toString (pkgs.writeShellScript "browser-stale-locks" ''
        host="$(${pkgs.coreutils}/bin/uname -n)"
        for lock in "$HOME/.config"/*/SingletonLock "$HOME/.config"/*/*/SingletonLock; do
          [ -L "$lock" ] || continue
          target="$(${pkgs.coreutils}/bin/readlink "$lock" 2>/dev/null)" || continue
          case "$target" in
            "$host"-*) pid="''${target#"$host"-}" ;;
            *) continue ;;
          esac
          case "$pid" in
            ""|*[!0-9]*) continue ;;
          esac
          if ! kill -0 "$pid" 2>/dev/null; then
            dir="$(${pkgs.coreutils}/bin/dirname "$lock")"
            ${pkgs.coreutils}/bin/rm -f "$dir/SingletonLock" "$dir/SingletonCookie" "$dir/SingletonSocket"
          fi
        done
      '');
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # High-Efficiency Image Thumbnailers for File Managers (PCManFM-Qt, Loupe):
  # heif.thumbnailer extracts embedded previews from HEIF/HEIC containers directly (<1ms).
  # raw.thumbnailer uses ImageMagick LibRaw header thumbnail extraction for DNG and camera RAWs (<2ms)
  # instead of performing full 50MB Bayer sensor debayering, eliminating file browsing hangs.
  xdg.dataFile."thumbnailers/heif.thumbnailer".text = ''
    [Thumbnailer Entry]
    TryExec=heif-thumbnailer
    Exec=heif-thumbnailer -s %s %i %o
    MimeType=image/heif;image/heic;image/heif-sequence;image/heic-sequence;image/avif;
  '';

  xdg.dataFile."thumbnailers/raw.thumbnailer".text = ''
    [Thumbnailer Entry]
    TryExec=magick
    Exec=magick -define dng:read-thumbnail=true %i[0] -thumbnail %sx%s -auto-orient %o
    MimeType=image/x-adobe-dng;image/x-canon-cr2;image/x-canon-cr3;image/x-canon-crw;image/x-nikon-nef;image/x-sony-arw;image/x-panasonic-rw2;image/x-olympus-orf;image/x-fuji-raf;image/x-raw;image/dng;image/x-sigma-x3f;image/x-sony-sr2;image/x-sony-srf;image/x-pentax-pef;image/x-olympus-raw;
  '';

  # Lutris defaults: no container locale generation or runtime update checks, no
  # winemenubuilder desktop entries, large-address-aware 32-bit titles.
  xdg.dataFile."lutris/system.yml" = {
    text = ''
      system:
        gamemode: false
        gamescope: false
        gamescope_game_res: ""
        gamescope_output_res: ""
        gamescope_window_mode: ""
        env:
          LANG: C.UTF-8
          UMU_RUNTIME_UPDATE: "0"
          WINEDLLOVERRIDES: winemenubuilder.exe=d
          WINEDEBUG: -all
          DXVK_LOG_LEVEL: error
          WINE_LARGE_ADDRESS_AWARE: "1"
          # Sandbox: games see a private fake home plus ~/Games only (verified with Z:\ listings).
          # Per game, add a folder with PRESSURE_VESSEL_FILESYSTEMS_RW or opt out with PRESSURE_VESSEL_SHARE_HOME: "1".
          PRESSURE_VESSEL_SHARE_HOME: "0"
          PRESSURE_VESSEL_FILESYSTEMS_RW: ${config.home.homeDirectory}/Games
          PRESSURE_VESSEL_FILESYSTEMS_RO: ${config.home.homeDirectory}/.local/share/umu:${config.home.homeDirectory}/.local/share/Steam/compatibilitytools.d
    '';
  };

  xdg.dataFile."lutris/runners/wine.yml" = {
    text = ''
      wine:
        version: GE-Proton11-12-x86_64
    '';
    force = true;
  };

  # Clips for the music widget record and `af` (fastfetch logos). The folder is the repo's dotfiles/animations, so it is
  # cloned with the config and anything added to it lands in the repo.
  home.file."${user.desktop.animationsDirectory}" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/animations";
    force = true;
  };
  home.sessionVariables.ANIMATIONS_DIR = "${config.home.homeDirectory}/${user.desktop.animationsDirectory}";
  xdg.configFile."environment.d/animations.conf".text = "ANIMATIONS_DIR=${config.home.homeDirectory}/${user.desktop.animationsDirectory}\n";

  xdg.configFile."hypr" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/hypr";
    force = true;
  };

  xdg.configFile."fuzzel" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/fuzzel";
    force = true;
  };


  xdg.configFile."fastfetch/config.jsonc" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/fastfetch.jsonc";
    force = true;
  };

  xdg.configFile."wallust" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/wallust";
    force = true;
  };

  # Event-driven MPRIS tracker so newly launched local players (mpv, etc.) are followed live.
  services.playerctld.enable = true;

  # Hide misleading / unused entries from application launcher (Fuzzel)
  xdg.desktopEntries."pcmanfm-qt-desktop-pref" = {
    name = "Desktop";
    noDisplay = true;
  };

  xdg.desktopEntries."org.opengamingcollective.rog-control-center" = {
    name = "ROG Control Center";
    noDisplay = true;
  };

  # Mutable user-managed MIME associations (allows casual right-click "Set as Default" in PCManFM-Qt)
  xdg.mimeApps.enable = false;


  # PCManFM-Qt: file-based config (app reads/writes this INI directly, no
  # other mechanism), so the few mixed settings live inline here.
  xdg.configFile."pcmanfm-qt/default/settings.conf" = {
    force = true;
    text = ''
      [Places]
      HiddenPlaces=${config.home.homeDirectory}/Desktop, menu:///applications/

      [System]
      Terminal=${user.desktop.terminal}
      Archiver=lxqt-archiver
      Font=Noto Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0

      [Thumbnail]
      ThumbnailLocalFilesOnly=true
      MaxThumbnailFileSize=16384
    '';
  };


  # Clipboard history recorders — supervised systemd replacements for the
  # unsupervised `wl-paste --watch cliphist store` one-shots previously
  # launched from Hyprland startup.lua. If a watcher dies (or Hyprland
  # restarts and the Wayland socket drops), systemd restarts it in 2s so
  # cliphist can never silently stop recording. Same process count as
  # before, no resident shell, zero extra battery cost.
  systemd.user.services.cliphist-text-watcher = {
    Unit = {
      Description = "Record text clipboard selections into cliphist history";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type text --watch ${pkgs.cliphist}/bin/cliphist store";
      Restart = "always";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  systemd.user.services.cliphist-image-watcher = {
    Unit = {
      Description = "Record image clipboard selections into cliphist history";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type image --watch ${pkgs.cliphist}/bin/cliphist store";
      Restart = "always";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  # Declarative color temperature and display CTM daemon managed by systemd
  systemd.user.services.hyprsunset = {
    Unit = {
      Description = "hyprsunset color temperature and gamma manager";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.hyprsunset}/bin/hyprsunset -i";
      Restart = "on-failure";
      RestartSec = "3s";
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };



  # The system's weekly nix.gc only expires /nix/var/nix/profiles generations.
  # User profiles (nix profile, home-manager) live in ~/.local/state/nix and
  # would otherwise pin old store paths forever. Same 14-day window as nix.gc.
  systemd.user.services.prune-user-generations = {
    Unit.Description = "Expire user Nix profile generations older than 14 days";
    Service = {
      Type = "oneshot";
      ExecStart = toString (pkgs.writeShellScript "prune-user-generations" ''
        for p in "${config.xdg.stateHome}/nix/profiles/profile" "${config.xdg.stateHome}/nix/profiles/home-manager"; do
          [ -e "$p" ] && ${pkgs.nix}/bin/nix-env --profile "$p" --delete-generations 14d
        done
        exit 0
      '');
    };
  };
  systemd.user.timers.prune-user-generations = {
    Unit.Description = "Weekly user Nix profile generation expiry";
    Timer = { OnCalendar = "weekly"; Persistent = true; };
    Install.WantedBy = [ "timers.target" ];
  };

  programs.alacritty.enable = true;

  xdg.configFile."alacritty/alacritty.toml" = {
    source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}/dotfiles/alacritty/alacritty.toml";
    force = true;
  };

  home.username = user.username;
  home.homeDirectory = user.homeDirectory;
  home.sessionPath = [ "$HOME/.local/bin" ];

  home.stateVersion = "26.11";

  programs.home-manager.enable = true;
}
