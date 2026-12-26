{ lib, pkgs, user, ... }:

{
  hardware.graphics.enable = true;

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  environment.variables = {
    EDITOR = lib.mkForce user.desktop.editor;
    TERMINAL = user.desktop.terminal;
    BROWSER = user.desktop.browser;
    FILEMANAGER = user.desktop.fileManager;
    GSETTINGS_SCHEMA_DIR =
      "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas";
  };

  programs.zsh.enable = true;
  programs.hyprland.enable = true;

  time.timeZone = user.timeZone;
  time.hardwareClockInLocalTime = user.hardwareClockInLocalTime;
  i18n.defaultLocale = user.locale;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.config.allowUnfree = true;

  # Offline HTML manuals (like python3-doc) are unused and occasionally break
  # nixos-unstable updates; keep `man` pages enabled.
  documentation.doc.enable = false;
}
