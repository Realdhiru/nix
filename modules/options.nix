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
      type = lib.types.enum [ "none" "intel" "amd" "nvidia" ];
      default = "none";
      description = "GPU vendor, set by scripts/bootstrap.sh. none uses plain Mesa. nvidia is experimental.";
    };

    flakeHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Flake output name of this host. `rebuild` uses it; null falls back to the machine host name.";
    };

    networkSandbox.allowedWindowsPrograms = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "osu!.exe" ];
      description = "Windows program names (.exe) that may use the network. All other .exe programs are denied by the OpenSnitch rules.";
    };
  };

  config = {
    desktop.user = lib.recursiveUpdate defaults cfg.settings;
    _module.args.user = cfg.user;
  };
}
