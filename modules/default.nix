# NixOS module that installs the whole desktop: system modules, overlays and Home Manager wiring.
# Used by the host configurations and exported as `nixosModules.default`.
inputs:
{ config, lib, ... }:

{
  imports = [
    inputs.home-manager.nixosModules.home-manager
    ./options.nix
    ./system/overlays.nix
    ./system/base.nix
    ./system/network.nix
    ./system/boot.nix
    ./system/users.nix
    ./system/services.nix
    ./system/hotspot.nix
    ./system/packages.nix
    ./system/fonts.nix
    ./system/gpu.nix
    ./system/power.nix
    ./system/gaming.nix
    ./system/security.nix
  ];

  config = {
    _module.args.inputs = inputs;

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "hm-backup";
      extraSpecialArgs = { inherit inputs; inherit (config.desktop) user; };
      users.${config.desktop.user.username} = import ../home.nix;
    };
  };
}
