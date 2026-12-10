{ config, lib, pkgs, ... }:

let
  gpu = config.desktop.gpu;
in
{
  config = lib.mkMerge [
    # Unknown vendor: install both VA-API drivers; libva picks the one that matches the GPU.
    (lib.mkIf (gpu == "auto") {
      hardware.graphics.extraPackages = with pkgs; [ intel-media-driver libvdpau-va-gl ];
    })

    (lib.mkIf (gpu == "intel") {
      hardware.graphics.extraPackages = with pkgs; [
        intel-media-driver
        intel-vaapi-driver
        libvdpau-va-gl
      ];
      environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";
    })

    # Mesa covers VA-API for AMD; only the driver name needs pinning.
    (lib.mkIf (gpu == "amd") {
      boot.initrd.kernelModules = [ "amdgpu" ];
      environment.sessionVariables.LIBVA_DRIVER_NAME = "radeonsi";
    })

    # Experimental: untested on real hardware.
    (lib.mkIf (gpu == "nvidia") {
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.nvidia = {
        modesetting.enable = true;
        open = true;
        package = config.boot.kernelPackages.nvidiaPackages.stable;
      };
      hardware.graphics.extraPackages = [ pkgs.nvidia-vaapi-driver ];
      environment.sessionVariables = {
        LIBVA_DRIVER_NAME = "nvidia";
        NVD_BACKEND = "direct";
      };
    })
  ];
}
