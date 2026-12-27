{
  lib,
  pkgs,
  ...
}:

let
  # Quickshell's stock wrapper only exposes qtbase/qtdeclarative/qtwayland/
  # qtsvg QML modules; the wrapper below adds QtMultimedia and qt6ct paths.
  qtmultimedia = pkgs.qt6Packages.qtmultimedia;
  qt6ct = pkgs.qt6Packages.qt6ct;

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
    bc
    socat
    libinput
    util-linux

    # Terminal & Shell
    alacritty
    fzf
    zoxide
    fastfetch
    htop

    # File Management & Archives
    ntfs3g
    pcmanfm-qt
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

    # Media & Display Plumbing
    mpvpaper
    awww
    playerctl
    brightnessctl
    cava
    kdePackages.breeze
    ffmpeg
    imagemagick
    kdePackages.kimageformats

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
    kdePackages.kdialog
    polkit_gnome
    hypridle
    quickshellWrapped
    qt6Packages.qtmultimedia
    wallust

    psmisc
    hyprsunset
    usbutils
    xorg-server

    # System / Desktop Integration
    file
    gsettings-desktop-schemas
  ];

  programs.appimage = {
    enable = true;
    binfmt = true;
  };
}
