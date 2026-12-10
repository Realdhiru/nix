# ASUS Vivobook S15 OLED (K5504VA): Intel Raptor Lake + Iris Xe. Machine facts only;
# desktop modules come from modules/default.nix.
{ lib, pkgs, user, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "NixOS";
  system.stateVersion = "25.11";

  desktop = {
    gpu = "intel";
    gaming.enable = true;
    networkSandbox.enable = true;
    hotspot.enable = true;
    settings = {
      username = "realdhiru";
      name = "D";
      homeDirectory = "/home/realdhiru";
      timeZone = "Asia/Kolkata";
      hardwareClockInLocalTime = true;
      keyboard.options = "grp:alt_shift_toggle";

      desktop.refreshRate = { ac = 120; battery = 60; };
      audio.echoCancelInput = "alsa_input.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__Mic1__source";
      power.platformProfiles = { ac = "performance"; battery = "balanced"; saver = "quiet"; };
    };
  };

  # Host-specific Intel GPU early KMS (i915 fastboot is always on in current kernels;
  # the old i915.fastboot= parameter was removed and is rejected by the driver).
  boot.initrd.kernelModules = [ "i915" ];

  # Host-specific swapfile & hibernate resume device configuration
  swapDevices = [
    {
      device = "/swapfile";
      size = 16 * 1024;
    }
  ];
  boot.resumeDevice = "/dev/disk/by-uuid/d0a20f82-2287-41fd-b017-617b84e4d4b6";
  boot.kernelParams = [
    "i915.enable_fbc=1"
    "i915.enable_psr=0"
    "resume_offset=39880704"
    # Webcam drops off USB when streaming starts; test: disable USB link power management (LPM) for it.
    "usbcore.quirks=3277:0022:k"
  ];

  # Charge ceiling: asusd (below) owns the 80% end threshold on this ASUS host and
  # re-applies it after hibernate/resume. TLP writes the same 80% value
  # (modules/system/power.nix); ASUS firmware has no start threshold.



  # ASUS Linux daemon is enabled only to hold the 80% charge ceiling.
  # Firmware profile switching and EPP linking remain disabled so TLP is the
  # only profile writer.
  services.asusd.enable = true;
  systemd.services.asusd.restartIfChanged = false;
  systemd.services.asus-shutdown.restartIfChanged = false;
  environment.etc."asusd/asusd.ron" = {
    mode = "0644";
    text = ''
      (
          charge_control_end_threshold: 80,
          base_charge_control_end_threshold: 80,
          disable_nvidia_powerd_on_battery: true,
          ac_command: "",
          bat_command: "",
          platform_profile_linked_epp: false,
          platform_profile_on_battery: Balanced,
          change_platform_profile_on_battery: false,
          platform_profile_on_ac: Performance,
          change_platform_profile_on_ac: false,
          profile_quiet_epp: Power,
          profile_balanced_epp: BalancePerformance,
          profile_performance_epp: Performance,
          profile_quiet_fan_preset: Quiet,
          profile_balanced_fan_preset: Balanced,
          profile_performance_fan_preset: Performance,
          armoury_panel_profile_quiet: Quiet,
          armoury_panel_profile_balanced: Balanced,
          armoury_panel_profile_performance: Performance,
          ac_profile: Performance,
          bat_profile: Balanced,
          boot_sound: false,
          panel_od: false,
          mini_led_mode: false,
          animatrix_mode: Off,
          screenpad_brightness: 0,
      )
    '';
  };


  # ASUS Vivobook S15 OLED (K5504VA) brightness-key rebind after
  # critical-battery hybrid-sleep. Keep this host workaround local.
  systemd.services."systemd-hybrid-sleep".serviceConfig.ExecStartPost = [
    (pkgs.writeShellScript "asus-brightness-rebind" ''
      set -u
      d=/sys/bus/auxiliary/drivers/video
      if [ ! -d "$d" ]; then
        exit 0
      fi
      echo "asus-brightness-rebind: re-arming acpi.video_bus.0 after hybrid-sleep"
      echo acpi.video_bus.0 > "$d"/unbind 2>/dev/null || true
      echo acpi.video_bus.0 > "$d"/bind 2>/dev/null || true
    '')
  ];

  # ASUS/ACPI lid switch uaccess is specific to this host's PNP0C0D path.
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "lid-uaccess-rule";
      destination = "/etc/udev/rules.d/70-lid-uaccess.rules";
      text = ''
        SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_PATH}=="pci-0000:00:1f.0-platform-PNP0C0D:01", ENV{ID_INPUT_SWITCH}=="1", TAG+="uaccess"
      '';
    })
  ];

  # Passwordless audio recovery is restricted to these exact modprobe calls.
  security.sudo.extraRules = [
    {
      users = [ user.username ];
      commands = [
        {
          command = "/run/current-system/sw/bin/modprobe -r snd_hda_intel snd_soc_avs";
          options = [ "NOPASSWD" ];
        }
        {
          command = "/run/current-system/sw/bin/modprobe snd_hda_intel";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  boot.extraModprobeConfig = ''
    options uvcvideo nodrop=1
  '';

  # Thunderbolt controllers stay out of aggressive runtime PM after observed USBSTS 0x401 resume
  # failures. Webcam 3277:0022 is excluded from USB power management. Intel iGPU clamp on battery.
  services.tlp.settings = {
    RUNTIME_PM_DENYLIST = "00:0d.0 00:0d.3";
    USB_DENYLIST = "3277:0022";
  } // lib.optionalAttrs user.power.balancedBatteryFirst {
    INTEL_GPU_MIN_FREQ_ON_BAT = 300;
    INTEL_GPU_MAX_FREQ_ON_BAT = 1100;
    INTEL_GPU_BOOST_FREQ_ON_BAT = 1100;
  };
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="usb", ATTR{idVendor}=="3277", ATTR{idProduct}=="0022", ATTR{power/control}="on", ATTR{power/autosuspend_delay_ms}="-1"
  '';
}
