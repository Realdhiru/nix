{ pkgs, user, ... }:

{
  users.users.${user.username} = {
    isNormalUser = true;
    description = user.name;
    home = user.homeDirectory;

    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "uinput"
      "ydotool"
    ];
    shell = pkgs.zsh;
  };

  # nixos-rebuild deliberately requires a password: a passwordless rebuild of a
  # user-writable flake is passwordless root for every process running as you.
  # TLP profile privileges live beside the battery-aware TLP service in
  # modules/system/power.nix.
}
