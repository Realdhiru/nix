{ config, lib, ... }:

# Outbound application firewall without a tray app: Windows programs (Wine/Proton games)
# get no network, everything else is allowed. Blocks miners/trackers in cracked games.
# To give a game network access, add its .exe name to desktop.networkSandbox.allowedWindowsPrograms.
let
  allowedWindowsPrograms = config.desktop.networkSandbox.allowedWindowsPrograms;
in
{
  services.opensnitch = {
    enable = true;
    settings = {
      DefaultAction = "allow";
      DefaultDuration = "once";
      InterceptUnknown = true;
    };
    rules = lib.optionalAttrs (allowedWindowsPrograms != [ ]) {
      "000-allow-listed-windows-programs" = {
        name = "000-allow-listed-windows-programs";
        enabled = true;
        precedence = true;
        action = "allow";
        duration = "always";
        operator = {
          type = "regexp";
          operand = "process.command";
          sensitive = false;
          data = "(" + lib.concatMapStringsSep "|" lib.escapeRegex allowedWindowsPrograms + ")";
        };
      };
    } // {
      "000-deny-windows-programs" = {
        name = "000-deny-windows-programs";
        enabled = true;
        precedence = true;
        action = "deny";
        duration = "always";
        operator = {
          type = "regexp";
          # Match Wine binaries, not ".exe" in argv: umu-run/Lutris carry the game path and stalled ~40s on dropped runtime checks.
          operand = "process.path";
          sensitive = false;
          data = ''/(wine|wine64|wine-preloader|wine64-preloader|wineserver)$'';
        };
      };
      "010-allow-nix-store" = {
        name = "010-allow-nix-store";
        enabled = true;
        action = "allow";
        duration = "always";
        operator = {
          type = "regexp";
          operand = "process.path";
          sensitive = false;
          data = "^/nix/store/";
        };
      };
    };
  };
}
