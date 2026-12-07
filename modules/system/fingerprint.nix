{ config, lib, ... }:

let
  cfg = config.hardware.fingerprint;
in
{
  # On by default: without a supported reader fprintd reports NoSuchDevice in ~0.1 s
  # and PAM falls through to the password. Hosts can set false to drop the fprintd stack.
  options.hardware.fingerprint.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Fingerprint unlock via fprintd for hyprlock and sudo.";
  };

  config = lib.mkIf cfg.enable {
    services.fprintd.enable = true;
    security.pam.services.hyprlock.fprintAuth = true;
    security.pam.services.sudo.fprintAuth = true;
  };
}
