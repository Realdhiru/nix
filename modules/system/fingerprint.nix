{ config, lib, ... }:

let
  cfg = config.hardware.fingerprint;
in
{
  # Opt-in per host: fingerprint readers differ, and a host without a supported
  # libfprint device must not get fprintAuth in PAM.
  options.hardware.fingerprint.enable = lib.mkEnableOption "fingerprint unlock via fprintd (hyprlock, sudo)";

  config = lib.mkIf cfg.enable {
    services.fprintd.enable = true;
    security.pam.services.hyprlock.fprintAuth = true;
    security.pam.services.sudo.fprintAuth = true;
  };
}
