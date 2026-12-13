# Generic defaults for every key a module reads from `user`.
# Per-person and per-machine values go in hosts/<host>/system.nix under desktop.settings.
# They are merged over this file through `desktop.settings` (modules/options.nix).
{
  username = "user";
  name = "User";
  homeDirectory = "/home/user";

  timeZone = "UTC";
  locale = "en_US.UTF-8";
  hardwareClockInLocalTime = false;
  keyboard = {
    layout = "us";
    options = "";
  };

  desktop = {
    terminal = "alacritty";
    browser = "brave";
    editor = "gram";
    fileManager = "pcmanfm-qt";
    repositoryDirectory = "nix";
    wallpaperDirectory = "Pictures/Wallpapers";
    animationsDirectory = "Pictures/animations";
    themeMode = "dark";
    refreshRate = { ac = 60; battery = 60; };
  };

  audio = {
    # Automatic power management and idle silence: disable keep-awake to allow
    # idle amplifier power gating, eliminating analog noise floor (brown noise).
    keepInternalSpeakerAwake = false;
    # PipeWire buffer tuning. null keeps PipeWire's own defaults; set per host after measuring xruns
    # (pw-top ERR column). headroom is ALSA frames added to the sink buffer.
    quantum = null;
    minQuantum = 32;
    maxQuantum = 2048;
    headroom = null;
  };

  power = {
    disableNmiWatchdog = true;
    # Battery-first Balanced: EPP balance_power, turbo stays on (race-to-sleep).
    balancedBatteryFirst = true;
    # false when the vendor daemon (asusd) owns the charge limit.
    chargeThresholdsByTlp = true;
    # Platform profile names differ per firmware; null leaves TLP's default. Set per host.
    platformProfiles = { ac = null; battery = null; saver = null; };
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
    # true = disable USB autosuspend system-wide. Prefer a per-device denylist in the host.
    disableUsbAutosuspend = false;
  };
}
