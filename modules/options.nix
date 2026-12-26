{ config, lib, ... }:

let
  cfg = config.desktop;
  defaults = import ../lib/defaults.nix;

  userModule = lib.types.submodule ({ name, ... }: {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        default = name;
        description = "Display / full name of this user account.";
      };
      homeDirectory = lib.mkOption {
        type = lib.types.str;
        default = "/home/${name}";
        description = "Home directory path for this user account.";
      };
      admin = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Grant wheel, networkmanager, and wifi-hotspot access to this user.";
      };
      extraGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional supplementary groups for this user.";
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        description = "Per-user overrides merged over desktop.user defaults.";
      };
      homeModules = lib.mkOption {
        type = lib.types.listOf lib.types.deferredModule;
        default = [ ];
        description = "Extra Home Manager modules imported exclusively for this user.";
      };
    };
  });

  resolvedUsers =
    if cfg.users != { } then
      lib.mapAttrs (uname: u: {
        name = u.name;
        homeDirectory = u.homeDirectory;
        admin = u.admin;
        extraGroups = u.extraGroups;
        homeModules = u.homeModules;
        userConfig = lib.recursiveUpdate cfg.user (u.settings // {
          username = uname;
          name = u.name;
          homeDirectory = u.homeDirectory;
        });
      }) cfg.users
    else {
      ${cfg.user.username} = {
        name = cfg.user.name;
        homeDirectory = cfg.user.homeDirectory;
        admin = true;
        extraGroups = [ ];
        homeModules = [ ];
        userConfig = cfg.user;
      };
    };
in
{
  options.desktop = {
    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Overrides merged over lib/defaults.nix. Machine facts and primary user defaults.";
    };

    user = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      readOnly = true;
      internal = true;
      description = "Resolved baseline settings handed to system modules and merged per user.";
    };

    users = lib.mkOption {
      type = lib.types.attrsOf userModule;
      default = { };
      description = "Multi-user account declarations. Empty falls back to a single admin user from desktop.settings.";
    };

    resolvedUsers = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      readOnly = true;
      internal = true;
      description = "Normalized user definitions including per-user Home Manager configs.";
    };

    gpu = lib.mkOption {
      type = lib.types.enum [ "none" "intel" "amd" "nvidia" ];
      default = "none";
      description = "GPU vendor, set by scripts/install.sh. none uses plain Mesa. nvidia is experimental.";
    };

    flakeHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Flake output name of this host. `rebuild` uses it; null falls back to the machine host name.";
    };

    personalDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Path to the user's personal flake directory (e.g. ~/user.<name>) for rebuild/update.";
    };
  };

  config = {
    desktop.user = lib.recursiveUpdate defaults cfg.settings;
    desktop.resolvedUsers = resolvedUsers;
    _module.args.user = cfg.user;
  };
}
