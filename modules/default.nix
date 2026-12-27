# NixOS module that installs the whole desktop: system modules, overlays and Home Manager wiring.
# Used by the host configurations and exported as `nixosModules.default`.
inputs:
{ config, ... }:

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
    ./system/apps.nix
    ./system/fonts.nix
    ./system/gpu.nix
    ./system/power.nix
  ];

  config = {
    _module.args.inputs = inputs;

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "hm-backup";
      extraSpecialArgs = { inherit inputs; };
      users = builtins.mapAttrs (_uname: u: {
        imports = [ ../home.nix ] ++ u.homeModules;
        _module.args.user = u.userConfig;
      }) config.desktop.resolvedUsers;
    };
  };
}
