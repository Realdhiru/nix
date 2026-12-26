# Generic template host (used by `nixosConfigurations.default` flake check).
# Real installations create ~/user.<username>/ via scripts/install.sh so ~/nix stays clean.
{ ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "nixos";
  system.stateVersion = "25.11";

  desktop = {
    gpu = "none";
    settings = { };
  };
}
