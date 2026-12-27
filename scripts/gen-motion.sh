#!/usr/bin/env bash
# Generates runtime motion files from dotfiles/hypr/motion-tokens.nix.
# dotfiles/hypr/motion.lua and dotfiles/hypr/scripts/quickshell/Motion.qml
# are verified byte-for-byte in flake.nix checks.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$REPO_DIR"

LUA_TARGET="dotfiles/hypr/motion.lua"
QML_TARGET="dotfiles/hypr/scripts/quickshell/Motion.qml"

TMP_LUA="$(mktemp "${LUA_TARGET}.tmp.XXXXXX")"
TMP_QML="$(mktemp "${QML_TARGET}.tmp.XXXXXX")"
trap 'rm -f "$TMP_LUA" "$TMP_QML"' EXIT

nix eval --raw --impure --expr '
  let lib = (builtins.getFlake (toString ./.)).inputs.nixpkgs.lib;
      gen = import ./lib/motion-gen.nix { inherit lib; };
      tokens = import ./dotfiles/hypr/motion-tokens.nix;
  in gen.motionLua tokens
' > "$TMP_LUA"

nix eval --raw --impure --expr '
  let lib = (builtins.getFlake (toString ./.)).inputs.nixpkgs.lib;
      gen = import ./lib/motion-gen.nix { inherit lib; };
      tokens = import ./dotfiles/hypr/motion-tokens.nix;
  in gen.motionQml tokens
' > "$TMP_QML"

mv -f "$TMP_LUA" "$LUA_TARGET"
mv -f "$TMP_QML" "$QML_TARGET"
chmod 644 "$LUA_TARGET" "$QML_TARGET"

echo "Successfully generated $LUA_TARGET and $QML_TARGET from motion-tokens.nix"
