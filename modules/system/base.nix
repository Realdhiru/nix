{ pkgs, user, ... }:

{
  hardware.graphics.enable = true;

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  environment.variables.GSETTINGS_SCHEMA_DIR =
    "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas";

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
}
