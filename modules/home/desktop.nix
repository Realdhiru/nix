{ config, pkgs, user, ... }:

{
  imports = [
    ./audio.nix
    ./desktop-state.nix
    ./monitors.nix
    ./quickshell.nix
    ./shell.nix
    ./spicetify.nix
    ./theme.nix
    ./wallpaper.nix
  ];

  home.sessionVariables.NIX_CONFIG_DIR = "${config.home.homeDirectory}/${user.desktop.repositoryDirectory}";
  home.sessionVariables.TERMINAL = user.desktop.terminal;
  home.sessionVariables.BROWSER = user.desktop.browser;
  home.sessionVariables.EDITOR = user.desktop.editor;
  home.sessionVariables.FILEMANAGER = user.desktop.fileManager;
  home.sessionVariables.HYPR_KEYBOARD_LAYOUT = user.keyboard.layout;
  home.sessionVariables.HYPR_KEYBOARD_OPTIONS = user.keyboard.options;

  # Universal Hardware Acceleration Wrapper for Brave & Web Apps:
  # Injects VA-API zero-copy and ANGLE GL flags into the PATH wrapper, ensuring
  # hardware decoding on Intel/AMD/Nvidia without relying on unparsed flags.conf.
  # Dynamically suppresses detached DownloadBubble popup subsurfaces via partial_view_enabled
  # profile preferences to prevent out-of-screen Wayland anchor offset bugs in app and multi-window modes.
  home.file.".local/bin/brave" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      for pref in "$HOME/.config/BraveSoftware/Brave-Browser/"*"/Preferences"; do
        if [ -f "$pref" ] && command -v jq >/dev/null 2>&1; then
          if jq -e '.download_bubble.partial_view_enabled != false' "$pref" >/dev/null 2>&1; then
            tmp="$pref.tmp.$$"
            jq '.download_bubble.partial_view_enabled = false' "$pref" > "$tmp" && mv -f "$tmp" "$pref"
          fi
        fi
      done

      exec ${pkgs.brave}/bin/brave \
        --use-gl=angle \
        --use-angle=gl \
        --enable-features=VaapiVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoEncoder,WaylandWindowDecorations \
        --enable-zero-copy \
        "$@"
    '';
  };

  # Declarative OnlyOffice Wrapper:
  # Enforces system window decorations to prevent CEF custom titlebar redraw/blanking drops under XWayland.
  home.file.".local/bin/onlyoffice-desktopeditors" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      exec ${pkgs.onlyoffice-desktopeditors}/bin/onlyoffice-desktopeditors --system-title-bar "$@"
    '';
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

  # Declarative High-Performance System Defaults for Lutris & Wine:
  # Universal across all hardware (Intel/AMD/Nvidia). Bypasses Pressure-Vessel container
  # locale generation stalls, disables startup network checks, mutes winemenubuilder I/O overhead,
  # enables asynchronous shader compiling, and extends memory addressing for 32-bit titles.
  xdg.dataFile."lutris/system.yml".text = ''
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
        DXVK_ASYNC: "1"
        WINE_LARGE_ADDRESS_AWARE: "1"
        __GL_SHADER_DISK_CACHE: "1"
  '';

  xdg.dataFile."lutris/runners/wine.yml" = {
    text = ''
      wine:
        version: GE-Proton11-12-x86_64
    '';
    force = true;
  };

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

  # Declarative mpv MPRIS plugin symlink (auto-tracked across nix store generations)
  xdg.configFile."mpv/scripts/mpris.so" = {
    source = "${pkgs.mpvScripts.mpris}/share/mpv/scripts/mpris.so";
    force = true;
  };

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
      Terminal=alacritty
      Archiver=lxqt-archiver
      Font=Noto Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0

      [Thumbnail]
      MaxThumbnailFileSize=262144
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
