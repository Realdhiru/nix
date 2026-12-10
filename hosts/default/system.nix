# Generic host. scripts/bootstrap.sh copies this directory to hosts/<name>/ and fills in the values.
{ ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "nixos";
  system.stateVersion = "25.11";

  desktop = {
    gpu = "auto";
    # On by default; set to false to drop a module:
    # gaming.enable = false;
    # networkSandbox.enable = false;
    # networkSandbox.allowedWindowsPrograms = [ "game.exe" ];
    # hotspot.enable = false;
    settings = {
      # Per-machine facts, for example:
      # desktop.refreshRate = { ac = 120; battery = 60; };
      # audio.echoCancelInput = "alsa_input...";
      # power.platformProfiles = { ac = "performance"; battery = "balanced"; saver = "low-power"; };
    };
  };
}
