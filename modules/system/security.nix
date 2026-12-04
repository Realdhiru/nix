{ ... }:

# Outbound application firewall. Windows programs (Wine/Proton games) get no network
# unless allowed per game in the OpenSnitch UI; Nix-installed software is trusted;
# anything else prompts. Blocks miners/trackers in cracked games from phoning home.
{
  services.opensnitch = {
    enable = true;
    settings = {
      DefaultAction = "deny";
      DefaultDuration = "once";
      InterceptUnknown = true;
    };
    rules = {
      "000-deny-windows-programs" = {
        name = "000-deny-windows-programs";
        enabled = true;
        precedence = true;
        action = "deny";
        duration = "always";
        operator = {
          type = "regexp";
          operand = "process.command";
          sensitive = false;
          data = ''\.exe\b'';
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
