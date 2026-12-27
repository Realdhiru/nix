{ lib, pkgs, user, ... }:

{
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.timeout = 0;
  boot.loader.systemd-boot.consoleMode = "max";

  boot.tmp.cleanOnBoot = true;

  boot.plymouth.enable = false;

  boot.consoleLogLevel = 3;

  boot.kernelParams = [
    "quiet"
    "bgrt_disable"
    "video=efifb:nobgrt"
    "fbcon=nodefer"
    "mem_sleep_default=s2idle"
    "rd.systemd.show_status=auto"
    "rd.udev.log_level=3"
  ]
  ++ lib.optional user.power.disableNmiWatchdog "nmi_watchdog=0"
  ++ lib.optional user.workarounds.disableUsbAutosuspend "usbcore.autosuspend=-1";


  boot.kernel.sysctl = {
    "kernel.kptr_restrict" = 2;
    "kernel.dmesg_restrict" = 1;
    "kernel.kexec_load_disabled" = 1;
    "kernel.yama.ptrace_scope" = 1;
    # Emergency hang recovery only: Alt+SysRq+S (sync), U (remount ro), B (reboot).
    "kernel.sysrq" = 176;
    "kernel.unprivileged_bpf_disabled" = 1;
    "net.core.bpf_jit_harden" = 2;
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.tcp_rfc1337" = 1;
    "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
    "net.ipv4.icmp_ignore_bogus_error_responses" = 1;
    "net.ipv4.conf.all.log_martians" = 1;
    "net.ipv4.conf.default.log_martians" = 1;
    "net.ipv4.conf.all.rp_filter" = 2;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv4.conf.default.accept_source_route" = 0;
    "net.ipv6.conf.all.accept_source_route" = 0;
    "net.ipv6.conf.default.accept_source_route" = 0;
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "fs.protected_hardlinks" = 1;
    "fs.protected_symlinks" = 1;
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;
    "fs.suid_dumpable" = 0;
  };

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };
  # zram-tuned VM: compressed RAM swap is far cheaper than dropping page cache,
  # so swap early (keeps browsers/IDEs responsive under pressure) and disable
  # disk-style swap readahead, which only adds latency on zram.
  boot.kernel.sysctl."vm.swappiness" = 180;
  boot.kernel.sysctl."vm.page-cluster" = 0;

  boot.supportedFilesystems = [ "ntfs" ];
}
