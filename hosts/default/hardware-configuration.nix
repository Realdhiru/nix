# Placeholder so the generic host evaluates and builds a VM.
# scripts/bootstrap.sh replaces this file with `nixos-generate-config --show-hardware-config`.
{ ... }:
{
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
  fileSystems."/boot" = {
    device = "/dev/disk/by-label/boot";
    fsType = "vfat";
  };
}
