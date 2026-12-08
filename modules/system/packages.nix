{ lib, pkgs, inputs, ... }:

let
  # Quickshell's stock wrapper only exposes qtbase/qtdeclarative/qtwayland/
  # qtsvg QML modules. Lock.qml needs QtMultimedia (MediaPlayer/VideoOutput)
  # for live video wallpapers, so wrap the binary to add its QML dir and
  # multimedia plugin path (libffmpegmediaplugin.so) to the search paths.
  qtmultimedia = pkgs.qt6Packages.qtmultimedia;
  qt6ct = pkgs.qt6Packages.qt6ct;
  # Launcher-safe flags: baked into the package so .desktop launches (fuzzel,
  # xdg-open, file manager) get them too, not only shells that see ~/.local/bin.
  braveAccelerated = pkgs.brave.override {
    commandLineArgs = lib.concatStringsSep " " [
      "--use-gl=angle"
      "--use-angle=gl"
      "--enable-features=VaapiVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoEncoder,WaylandWindowDecorations"
      "--enable-zero-copy"
    ];
  };

  # OnlyOffice CEF draws its own titlebar, which blanks under XWayland; force the
  # system one. The .desktop file is rewritten so launcher starts use the wrapper.
  onlyofficeSystemTitlebar = pkgs.symlinkJoin {
    name = "onlyoffice-desktopeditors-system-titlebar";
    paths = [ pkgs.onlyoffice-desktopeditors ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/onlyoffice-desktopeditors --add-flags --system-title-bar
      for f in $out/share/applications/*.desktop; do
        src=$(readlink -f "$f"); rm "$f"
        sed "s|${pkgs.onlyoffice-desktopeditors}/bin/|$out/bin/|g" "$src" > "$f"
      done
    '';
  };

  quickshellWrapped = pkgs.symlinkJoin {
    name = "quickshell-wrapped";
    paths = [ pkgs.quickshell ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/quickshell \
        --prefix NIXPKGS_QT6_QML_IMPORT_PATH ':' "${qtmultimedia}/lib/qt-6/qml" \
        --prefix QT_PLUGIN_PATH ':' "${qtmultimedia}/lib/qt-6/plugins:${qt6ct}/lib/qt-6/plugins"
    '';
  };
in
{
  environment.systemPackages = with pkgs; [
    # CLI & Core Utilities
    vim
    git
    curl
    wget
    tree
    jq
    yq-go
    bc
    socat
    libinput
    python3
    weathr
    util-linux
    v4l-utils

    # Development & Terminal
    tmux
    alacritty
    fzf
    zoxide
    fastfetch
    htop
    claude-code

    # Browsers
    inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.default
    braveAccelerated

    # Communication
    thunderbird

    # File Management
    ntfs3g
    pcmanfm-qt
    kdePackages.filelight
    lxqt.lxqt-archiver
    unrar
    (p7zip.override { enableUnfree = true; })
    unzip
    ffmpegthumbnailer
    gdk-pixbuf
    librsvg
    webp-pixbuf-loader
    libheif
    libjxl

    # Launchers & Clipboard
    fuzzel
    fd
    wl-clipboard
    cliphist

    # Screenshots & Recording
    grim
    slurp
    grimblast
    hyprpicker
    gpu-screen-recorder-gtk
    tesseract-fast

    # Media & Display
    (mpv.override { scripts = [ mpvScripts.mpris ]; })
    mpvpaper
    awww
    playerctl
    brightnessctl
    cava
    loupe
    ffmpeg
    imagemagick
    kdePackages.kimageformats

    # Documents & Creative
    kdePackages.okular
    kdePackages.gwenview
    kdePackages.breeze
    onlyofficeSystemTitlebar
    obsidian
    blender
    kdePackages.kdenlive
    parabolic

    # Audio & Networking
    pwvucontrol
    alsa-utils
    networkmanagerapplet

    # Power & Sensors
    acpi
    iw
    lm_sensors

    # Desktop Integration
    libnotify
    polkit_gnome
    hypridle
    quickshellWrapped
    qt6Packages.qtmultimedia
    wallust

    powertop
    psmisc
    hyprsunset
    usbutils
    repomix
    xorg-server

    # System / Desktop Integration
    file
    gsettings-desktop-schemas

    antigravity-hub
    chatgpt
    opencode
    gram
    nil
    vscode-langservers-extracted
    lua-language-server
    rustc
    cargo
    budslink
    inputs.fray.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  programs.appimage = {
    enable = true;
    binfmt = true;
  };
}
