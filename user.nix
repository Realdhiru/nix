{
  # Identity and personal defaults. Machine facts belong in hosts/<host>/system.nix.
  username = "realdhiru";
  name = "D";
  homeDirectory = "/home/realdhiru";

  timeZone = "Asia/Kolkata";
  locale = "en_US.UTF-8";
  hardwareClockInLocalTime = true;
  keyboard = {
    layout = "us";
    options = "grp:alt_shift_toggle";
  };

  desktop = {
    terminal = "alacritty";
    browser = "brave";
    editor = "gram";
    fileManager = "pcmanfm-qt";
    repositoryDirectory = "nix";
    wallpaperDirectory = "Pictures/Wallpapers";
    wallpaperOrganizerProjectsDirectory = "Projects/Wallpapers";
    themeMode = "dark";
    refreshRate = { ac = 120; battery = 60; };
  };

  audio = {
    # Automatic power management and idle silence: disable keep-awake to allow
    # idle amplifier power gating, eliminating analog noise floor (brown noise).
    keepInternalSpeakerAwake = false;
    # Physical mic feeding the WebRTC echo-cancel "Clean Microphone". Mic1 is the
    # built-in digital array (its mute drives the keyboard mic LED); Mic2 is the
    # headset jack, which records silence when nothing is plugged in.
    echoCancelInput = "alsa_input.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__Mic1__source";
  };

  power = {
    disableNmiWatchdog = true;
    # Battery-first Balanced: EPP balance_power + iGPU capped at 1100 MHz on
    # battery. Turbo stays on (race-to-sleep), so the desktop stays responsive.
    balancedBatteryFirst = true;
    # User-selected TLP behavior. The host module adds only detected hardware
    # settings (battery name, Intel GPU controls, supported platform profiles).
    platformProfiles = {
      ac = "performance";
      battery = "balanced";
      saver = "quiet";
    };
    tlpSettings = {
      CPU_SCALING_GOVERNOR_ON_AC = "powersave";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      CPU_SCALING_GOVERNOR_ON_SAV = "powersave";

      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
      CPU_ENERGY_PERF_POLICY_ON_BAT = "balance_performance";
      CPU_ENERGY_PERF_POLICY_ON_SAV = "power";

      CPU_BOOST_ON_AC = 1;
      CPU_BOOST_ON_BAT = 1;
      CPU_BOOST_ON_SAV = 0;

      CPU_HWP_DYN_BOOST_ON_AC = 1;
      CPU_HWP_DYN_BOOST_ON_BAT = 0;
      CPU_HWP_DYN_BOOST_ON_SAV = 0;

      CPU_MAX_PERF_ON_AC = 100;
      CPU_MAX_PERF_ON_BAT = 100;
      CPU_MAX_PERF_ON_SAV = 60;

      RUNTIME_PM_ON_AC = "auto";
      RUNTIME_PM_ON_BAT = "auto";
      RUNTIME_PM_ON_SAV = "auto";

      PCIE_ASPM_ON_AC = "default";
      PCIE_ASPM_ON_BAT = "powersupersave";
      PCIE_ASPM_ON_SAV = "powersupersave";

      NVME_APST_CHAR_ENABLE_ON_BAT = 1;
      AHCI_RUNTIME_PM_ON_BAT = "auto";
      AHCI_RUNTIME_PM_TIMEOUT = 15;

      SCHED_POWERSAVE_ON_BAT = 1;

      WIFI_PWR_ON_AC = "off";
      WIFI_PWR_ON_BAT = "on";
      WIFI_PWR_ON_SAV = "on";

      SOUND_POWER_SAVE_ON_AC = 1;
      SOUND_POWER_SAVE_ON_BAT = 1;
      SOUND_POWER_SAVE_CONTROLLER = "Y";
    };
  };

  workarounds = {
    # USB autosuspend was disabled globally (376a0b9) for the webcam, whose
    # failure turned out to be physical (hinge cable). The camera stays excluded
    # via TLP USB_DENYLIST + a udev power/control=on rule, so every other USB
    # device can autosuspend again. true = disable autosuspend system-wide.
    disableUsbAutosuspend = false;
  };
}
