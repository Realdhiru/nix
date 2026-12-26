{ config, lib, pkgs, ... }:

{
  # Standard account metadata service so display managers and lockscreens can enumerate users.
  services.accounts-daemon.enable = true;

  users.users = builtins.mapAttrs (_uname: u: {
    isNormalUser = true;
    description = u.name;
    home = u.homeDirectory;

    extraGroups = [
      "video"
      "uinput"
      "ydotool"
    ]
    ++ lib.optionals u.admin [ "wheel" "networkmanager" "wifi-hotspot" ]
    ++ u.extraGroups;

    shell = pkgs.zsh;
  }) config.desktop.resolvedUsers;
}
