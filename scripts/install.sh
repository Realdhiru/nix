#!/usr/bin/env bash
# Bootstraps a personal configuration directory (~/user.<username> by default) that
# consumes this distro flake without modifying ~/nix. Supports fresh installs and
# restoring an existing ~/user.<username> backup on a new machine (--from).
set -euo pipefail

die() { printf 'install: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Usage: scripts/install.sh [options]
  --from DIR        restore an existing personal directory (e.g. ~/user.realdhiru)
                    on this machine: keeps user.nix/hypr.lua, refreshes hardware-configuration.nix
  --dir DIR         target personal directory (default: ~/user.<user>)
  --host NAME       flake host name (default: this machine's host name)
  --user NAME       primary login name (default: current user)
  --name TEXT       full name (default: from passwd)
  --gpu VENDOR      intel | amd | nvidia | none (default: detected, never asked)
  --timezone TZ     default: current system time zone
  --locale LOCALE   default: $LANG or en_US.UTF-8
  --layout LAYOUT   keyboard layout (default: current layout or us)
  --refresh-ac HZ   internal panel refresh rate on AC (default: 60)
  --refresh-battery HZ  internal panel refresh rate on battery (default: 60)
  --windows yes|no  Windows dual boot, keeps the hardware clock in local time (default: detected)
  --asus yes|no     enable asusd and let it own the charge limit (default: detected)
  --yes             accept every default and switch without asking
  --no-switch       write and check the personal flake, do not build or switch
EOF
}

from_dir="" dest="" host="" user="" fullname="" gpu="" tz="" locale="" layout="" refresh_ac="" refresh_bat="" windows="" asus="" assume_yes=0 switch=1
while [ $# -gt 0 ]; do
  case $1 in
    --from) from_dir=${2:?}; shift 2 ;;
    --dir) dest=${2:?}; shift 2 ;;
    --host) host=${2:?}; shift 2 ;;
    --user) user=${2:?}; shift 2 ;;
    --name) fullname=${2:?}; shift 2 ;;
    --gpu) gpu=${2:?}; shift 2 ;;
    --timezone) tz=${2:?}; shift 2 ;;
    --locale) locale=${2:?}; shift 2 ;;
    --layout) layout=${2:?}; shift 2 ;;
    --refresh-ac) refresh_ac=${2:?}; shift 2 ;;
    --refresh-battery) refresh_bat=${2:?}; shift 2 ;;
    --windows) windows=${2:?}; shift 2 ;;
    --asus) asus=${2:?}; shift 2 ;;
    --yes) assume_yes=1; shift ;;
    --no-switch) switch=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

[ -e /etc/NIXOS ] || die "this is not a NixOS system. Install NixOS first (graphical installer, no desktop)."
[ "$(id -u)" -ne 0 ] || die "run as your normal user, not root."
[ -d /sys/firmware/efi ] || die "UEFI boot required (systemd-boot)."
command -v git >/dev/null || die "git is missing. Run: nix-shell -p git"
command -v nixos-generate-config >/dev/null || die "nixos-generate-config not found."

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export NIX_CONFIG="experimental-features = nix-command flakes"

detect_gpu() {
  local vendors v
  vendors=$(cat /sys/class/drm/card*/device/vendor 2>/dev/null | sort -u | tr '\n' ' ')
  # The integrated GPU drives the display on hybrid laptops, so it wins.
  for v in "0x8086:intel" "0x1002:amd" "0x10de:nvidia"; do
    case " $vendors" in *" ${v%%:*} "*) echo "${v##*:}"; return ;; esac
  done
  echo none
}

ask() { # ask VAR "prompt" default
  local var=$1 prompt=$2 def=$3 reply
  if [ -n "${!var}" ]; then return; fi
  if [ "$assume_yes" -eq 1 ] || [ ! -t 0 ]; then printf -v "$var" '%s' "$def"; return; fi
  read -r -p "$prompt [$def]: " reply
  printf -v "$var" '%s' "${reply:-$def}"
}

def_host=$(hostname | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n-' '-' | sed 's/^-*//; s/-*$//')
def_name=$(getent passwd "$USER" | cut -d: -f5 | cut -d, -f1)
def_tz=$(timedatectl show -p Timezone --value 2>/dev/null || true)
def_layout=$(localectl status 2>/dev/null | awk -F': *' '/X11 Layout/{print $2; exit}' || true)

if [ -n "$from_dir" ]; then
  [ -d "$from_dir" ] || die "--from directory not found: $from_dir"
  dest=$(cd "$from_dir" && pwd)
  [ -f "$dest/flake.nix" ] && [ -f "$dest/user.nix" ] || die "$dest must contain flake.nix and user.nix"
  ask host "Host name (must match nixosConfigurations.<name> in $dest/flake.nix)" "${def_host:-nixos}"
  nixos-generate-config --show-hardware-config > "$dest/hardware-configuration.nix"
  sed -i \
    -e "s|distro\.url = \"git+file://[^\"]*\";|distro.url = \"git+file://$repo\";|g" \
    -e "s|desktop\.personalDir = \"[^\"]*\";|desktop.personalDir = \"$dest\";|g" \
    "$dest/flake.nix"
  if [ ! -f "$dest/hardware.nix" ]; then
    [ -n "$gpu" ] || gpu=$(detect_gpu)
    cat > "$dest/hardware.nix" <<EOF
{ ... }:
{
  networking.hostName = "$host";
  system.stateVersion = "25.11";
  desktop.gpu = "$gpu";
}
EOF
  fi
  if [ -d "$dest/.git" ]; then
    git -C "$dest" add -A
  fi
else
  ask host "Host name" "${def_host:-nixos}"
  ask user "Login name" "$USER"
  ask fullname "Full name" "${def_name:-$user}"
  [ -n "$gpu" ] || gpu=$(detect_gpu)
  echo "GPU: $gpu (override with --gpu)"
  ask tz "Time zone" "${def_tz:-UTC}"
  ask locale "Locale" "${LANG:-en_US.UTF-8}"
  ask layout "Keyboard layout" "${def_layout:-us}"

  def_win=no
  { ls /boot/EFI/Microsoft /boot/efi/EFI/Microsoft; } >/dev/null 2>&1 && def_win=yes
  [ -n "$windows" ] || windows=$def_win
  if [ -z "$asus" ]; then if grep -qi asus /sys/class/dmi/id/sys_vendor 2>/dev/null; then asus=yes; else asus=no; fi; fi
  [ -z "$refresh_ac" ] || : ${refresh_bat:=60}

  [[ $host =~ ^[a-z][a-z0-9-]*$ ]] || die "host name must match [a-z][a-z0-9-]*."
  [[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "invalid login name."
  [[ $gpu =~ ^(intel|amd|nvidia|none)$ ]] || die "gpu must be intel, amd, nvidia or none."
  [[ $tz =~ ^[A-Za-z0-9_/+-]+$ ]] || die "invalid time zone."
  [[ $locale =~ ^[A-Za-z0-9_.@-]+$ ]] || die "invalid locale."
  [[ $layout =~ ^[A-Za-z0-9_,-]+$ ]] || die "invalid keyboard layout."
  for r in "$refresh_ac" "$refresh_bat"; do [[ -z $r || $r =~ ^[0-9]+$ ]] || die "refresh rate must be a number."; done
  [[ $windows =~ ^(yes|no)$ ]] || die "--windows must be yes or no."
  [[ $asus =~ ^(yes|no)$ ]] || die "--asus must be yes or no."
  fullname=${fullname//[\"\\\$]/}
  [ "$gpu" != nvidia ] || echo "note: NVIDIA support is experimental."

  [ -n "$dest" ] || dest="$HOME/user.$user"
  [ ! -e "$dest" ] || die "$dest already exists (use --from $dest to restore/refresh hardware on this PC)."

  mkdir -p "$dest"
  nixos-generate-config --show-hardware-config > "$dest/hardware-configuration.nix"

  cat > "$dest/flake.nix" <<EOF
{
  description = "Personal NixOS configuration ($user@$host)";

  inputs = {
    distro.url = "git+file://$repo";
    nixpkgs.follows = "distro/nixpkgs";
  };

  outputs = inputs@{ distro, nixpkgs, ... }:
    let
      system = "x86_64-linux";
    in {
      nixosConfigurations.$host = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { personalInputs = inputs; };
        modules = [
          distro.nixosModules.default
          ./hardware-configuration.nix
          ./hardware.nix
          ./user.nix
          {
            desktop.flakeHost = "$host";
            desktop.personalDir = "$dest";
          }
        ];
      };
    };
}
EOF

  {
    echo "{ ... }:"
    echo "{"
    echo "  networking.hostName = \"$host\";"
    echo "  system.stateVersion = \"25.11\";"
    echo ""
    echo "  desktop = {"
    echo "    gpu = \"$gpu\";"
    echo "    settings = {"
    echo "      timeZone = \"$tz\";"
    echo "      locale = \"$locale\";"
    echo "      keyboard.layout = \"$layout\";"
    [ -z "$refresh_ac" ] || echo "      desktop.refreshRate = { ac = $refresh_ac; battery = $refresh_bat; };"
    [ "$windows" != yes ] || echo "      hardwareClockInLocalTime = true;"
    [ "$asus" != yes ] || echo "      power.chargeThresholdsByTlp = false;"
    echo "    };"
    echo "  };"
    if [ "$asus" = yes ]; then
      echo ""
      echo "  services.asusd.enable = true;"
    fi
    echo "}"
  } > "$dest/hardware.nix"

  cat > "$dest/hypr.lua" <<'EOF'
-- Personal Hyprland overrides (loaded automatically via ~/.config/hypr-personal/init.lua).
-- Add your personal keybinds, web apps, and window rules here without touching ~/nix.
EOF

  cat > "$dest/user.nix" <<EOF
# Personal configuration — add your users, apps, extra services, and overrides here.
# Keep all machine-specific hardware settings in hardware.nix so this file stays portable.
{ pkgs, ... }:
{
  desktop.users.$user = {
    name = "$fullname";
    admin = true;
    # Per-user Home Manager overrides:
    homeModules = [
      ({ ... }: {
        xdg.configFile."hypr-personal/init.lua".source = ./hypr.lua;
      })
    ];
  };

  # Add extra personal packages here:
  # environment.systemPackages = with pkgs; [ ];
}
EOF

  git -C "$dest" init -q
  git -C "$dest" add -A
fi

echo "Checking evaluation for $dest#$host..."
nix eval --raw "git+file://$dest#nixosConfigurations.$host.config.system.build.toplevel.drvPath" >/dev/null \
  || die "evaluation failed. Fix $dest and rerun nix eval."
echo "OK."

[ "$switch" -eq 1 ] || { echo "Next: sudo nixos-rebuild switch --flake git+file://$dest#$host"; exit 0; }

echo "The first build downloads and builds a lot. Expect a long wait."
if [ "$assume_yes" -ne 1 ]; then
  read -r -p "Build and switch now? [y/N] " reply
  [[ $reply =~ ^[Yy]$ ]] || { echo "Skipped. Run: sudo nixos-rebuild switch --flake git+file://$dest#$host"; exit 0; }
fi
sudo nixos-rebuild switch --flake "git+file://$dest#$host" --option experimental-features "nix-command flakes"
echo "Done. Reboot, then log in on the Hyprland session."
