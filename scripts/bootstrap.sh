#!/usr/bin/env bash
# Prepares this checkout for the current machine: writes hosts/<host>/ from hosts/default,
# stages it, checks that it evaluates, then offers to switch. Run on an installed NixOS system.
set -euo pipefail

die() { printf 'bootstrap: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Usage: scripts/bootstrap.sh [options]
  --host NAME       flake host name (default: this machine's host name)
  --user NAME       login name (default: current user)
  --name TEXT       full name (default: from passwd)
  --gpu VENDOR      intel | amd | nvidia | none (default: detected, never asked)
  --timezone TZ     default: current system time zone
  --locale LOCALE   default: $LANG or en_US.UTF-8
  --layout LAYOUT   keyboard layout (default: current layout or us)
  --refresh-ac HZ   internal panel refresh rate on AC (asked only when a panel exists; default 60)
  --refresh-battery HZ  internal panel refresh rate on battery (default 60)
  --windows yes|no  Windows dual boot, keeps the hardware clock in local time (default: detected)
  --asus yes|no     enable asusd and let it own the charge limit (asked only on ASUS hardware)
  --yes             accept every default and switch without asking
  --no-switch       write and check the host, do not build or switch
EOF
}

host="" user="" fullname="" gpu="" tz="" locale="" layout="" refresh_ac="" refresh_bat="" windows="" asus="" assume_yes=0 switch=1
while [ $# -gt 0 ]; do
  case $1 in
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
git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$repo is not a git checkout. Use git clone."
case $repo in
  "$HOME"/*) repo_rel=${repo#"$HOME"/} ;;
  *) die "clone the repository inside your home directory (the desktop links its dotfiles from there)." ;;
esac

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

ask host "Host name" "${def_host:-nixos}"
ask user "Login name" "$USER"
ask fullname "Full name" "${def_name:-$user}"
[ -n "$gpu" ] || gpu=$(detect_gpu)
echo "GPU: $gpu (override with --gpu)"
ask tz "Time zone" "${def_tz:-UTC}"
ask locale "Locale" "${LANG:-en_US.UTF-8}"
ask layout "Keyboard layout" "${def_layout:-us}"

has_panel=0
for d in /sys/class/drm/card*-eDP-* /sys/class/drm/card*-LVDS-* /sys/class/drm/card*-DSI-*; do [ -e "$d" ] && has_panel=1; done
if [ "$has_panel" -eq 1 ]; then
  ask refresh_ac "Internal panel refresh on AC (Hz, highest your panel supports)" 60
  ask refresh_bat "Internal panel refresh on battery (Hz, lower saves power)" 60
fi
def_win=no
{ ls /boot/EFI/Microsoft /boot/efi/EFI/Microsoft; } >/dev/null 2>&1 && def_win=yes
ask windows "Windows on this machine (dual boot)? yes/no" "$def_win"
if grep -qi asus /sys/class/dmi/id/sys_vendor 2>/dev/null; then ask asus "ASUS laptop: enable asusd (charge limit, fan profiles)? yes/no" yes; else asus=no; fi

[[ $host =~ ^[a-z][a-z0-9-]*$ ]] || die "host name must match [a-z][a-z0-9-]*."
[ "$host" != default ] || die "'default' is the template host. Pick another name."
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "invalid login name."
[[ $gpu =~ ^(intel|amd|nvidia|none)$ ]] || die "gpu must be intel, amd, nvidia or none."
[[ $tz =~ ^[A-Za-z0-9_/+-]+$ ]] || die "invalid time zone."
[[ $locale =~ ^[A-Za-z0-9_.@-]+$ ]] || die "invalid locale."
[[ $layout =~ ^[A-Za-z0-9_,-]+$ ]] || die "invalid keyboard layout."
for r in "$refresh_ac" "$refresh_bat"; do [[ -z $r || $r =~ ^[0-9]+$ ]] || die "refresh rate must be a number."; done
[[ $windows =~ ^(yes|no)$ ]] || die "--windows must be yes or no."
[[ $asus =~ ^(yes|no)$ ]] || die "--asus must be yes or no."
fullname=${fullname//[\"\\\$]/}
dest=$repo/hosts/$host
[ ! -e "$dest" ] || die "hosts/$host already exists."

[ "$gpu" != nvidia ] || echo "note: NVIDIA support is experimental."

cp -r "$repo/hosts/default" "$dest"
nixos-generate-config --show-hardware-config > "$dest/hardware-configuration.nix"

sed -i \
  -e "s|networking.hostName = \"nixos\";|networking.hostName = \"$host\";|" \
  -e "s|gpu = \"none\";|gpu = \"$gpu\";|" \
  "$dest/system.nix"

identity=$(mktemp)
trap 'rm -f "$identity"' EXIT
{
  echo "      username = \"$user\";"
  echo "      name = \"$fullname\";"
  echo "      homeDirectory = \"$HOME\";"
  echo "      timeZone = \"$tz\";"
  echo "      locale = \"$locale\";"
  echo "      keyboard.layout = \"$layout\";"
  [ -z "$refresh_ac" ] || echo "      desktop.refreshRate = { ac = $refresh_ac; battery = $refresh_bat; };"
  [ "$windows" != yes ] || echo "      hardwareClockInLocalTime = true;"
  [ "$asus" != yes ] || echo "      power.chargeThresholdsByTlp = false;"
  [ "$repo_rel" = nix ] || echo "      desktop.repositoryDirectory = \"$repo_rel\";"
  echo
} > "$identity"
sed -i "/^    settings = {\$/r $identity" "$dest/system.nix"
[ "$asus" != yes ] || sed -i '/^  system.stateVersion/a\  services.asusd.enable = true;' "$dest/system.nix"

git -C "$repo" add -A "hosts/$host"
echo "Wrote hosts/$host (staged). Checking that it evaluates..."
nix eval --raw "git+file://$repo#nixosConfigurations.$host.config.system.build.toplevel.drvPath" >/dev/null \
  || die "evaluation failed. Fix hosts/$host/system.nix and rerun nix eval."
echo "OK."

[ "$switch" -eq 1 ] || { echo "Next: sudo nixos-rebuild switch --flake git+file://$repo#$host"; exit 0; }

echo "The first build downloads and builds a lot. Expect a long wait."
if [ "$assume_yes" -ne 1 ]; then
  read -r -p "Build and switch now? [y/N] " reply
  [[ $reply =~ ^[Yy]$ ]] || { echo "Skipped. Run: sudo nixos-rebuild switch --flake git+file://$repo#$host"; exit 0; }
fi
sudo nixos-rebuild switch --flake "git+file://$repo#$host" --option experimental-features "nix-command flakes"
echo "Done. Reboot, then log in on the Hyprland session."
