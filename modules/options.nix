{ config, lib, ... }:

let
  cfg = config.desktop;
  defaults = import ../lib/defaults.nix;
in
{
  options.desktop = {
    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Overrides merged over lib/defaults.nix. Per-person values and per-host machine facts.";
    };

    user = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      readOnly = true;
      internal = true;
      description = "Resolved settings handed to every module as the `user` argument.";
    };

    gpu = lib.mkOption {
      type = lib.types.enum [ "auto" "intel" "amd" "nvidia" ];
      default = "auto";
      description = "GPU vendor. auto installs the Intel and AMD video-acceleration drivers and lets libva pick; nvidia is experimental.";
    };

    flakeHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Flake output name of this host. `rebuild` uses it; null falls back to the machine host name.";
    };

    gaming.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Wine/Proton/Lutris tooling, GameMode, MangoHud and the Lutris sandbox defaults. No games are installed.";
    };
    networkSandbox = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "OpenSnitch outbound firewall that denies Windows programs network access.";
      };
      allowedWindowsPrograms = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "osu!.exe" ];
        description = "Windows program names (.exe) that may use the network.";
      };
    };
    hotspot.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Wi-Fi hotspot service. It only runs when started from the network panel.";
    };
  };

  config = {
    desktop.user = lib.recursiveUpdate defaults cfg.settings;
    _module.args.user = cfg.user;
  };
}
