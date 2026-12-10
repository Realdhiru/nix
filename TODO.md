# TODO: pending work ledger

Rules for AI agents:
- This file lists only pending work. Delete an item when it is done and verified.
- Add new asks here as they come up. Never drop an older item.
- When told "do the TODO" or "do item X", read the item, do it, verify, delete it, commit via `rebuild "message"`.
- Keep entries plain: one fact per line, no hype.
- Related rules: `AGENTS.md`.

## Goal

Publish this repo as a NixOS-based desktop distro, like Omarchy or HyDE.
- No ISO. Users install stock NixOS (graphical installer, no desktop), then run a bootstrap script.
- Nothing may depend on this machine, user name, GPU or `~/Projects`.
- Project name is not chosen yet.

## Distro publishing: remaining

Done 2026-12-10: audit, `desktop.settings` layer (`lib/defaults.nix`, `modules/options.nix`), opt-in modules, `desktop.gpu`, `nixosModules.default`, `hosts/default`, `scripts/bootstrap.sh`, support matrix, CONTRIBUTING, issue templates. `nix flake check` passes; the default host VM builds and boots to a login prompt.

Decisions:
- [ ] Choose the project name.
- [ ] Decide on a binary cache (Cachix) to avoid long first builds.
- [ ] `homeModules.default` and a flake template were skipped: the Home Manager part needs `desktop.user` from the NixOS module and the dotfiles link from `~/nix`. Confirm that `nixosModules.default` is enough.

Testing:
- [ ] Run `scripts/bootstrap.sh` without `--no-switch` on a clean NixOS VM (only the `--no-switch` path was run).
- [ ] Boot the default host VM with a display and confirm the Hyprland session starts.
- [ ] Test on non-ASUS hardware (second person).
- [ ] Test `desktop.gpu = "amd"` and `"nvidia"` on real hardware.

Cleanup found in the audit:
- [ ] `dotfiles/hypr/scripts/fuzzel_menu.sh:199,203`: remove the `~/Projects/emoji.db` and `glyph.db` fallbacks.
- [ ] `desktop.wallpaperOrganizerProjectsDirectory` defaults to `Projects/Wallpapers` (guarded by `-d`); move it to `hosts/nixos` and drop the default.
- [ ] Check that the hotspot panel in Quickshell degrades cleanly when `desktop.hotspot.enable = false` or the machine has no Wi-Fi.
- [ ] Review `lib/defaults.nix` TLP block for non-Intel CPUs.

Publishing:
- [ ] README: add screenshots and a one-line description.
- [ ] Tag a release after testing. Flake update routine: `update`, test, tag.
- [ ] Publish the repo.

## 9. Hyprland upstream issue: partial Lua bind set after failed reload

Task: verify the repro, then file the issue on hyprwm/Hyprland. Do not modify `~/.config/hypr`; test in a nested Hyprland or temp config.

Background (2026-12-09, Hyprland 0.57.2, commit 11cbc6c):
- `~/.config/hypr/keybinds.lua` has 134 binds, including zoom binds that call `hl.config({cursor = {zoom_factor = ...}})`.
- One code path allowed up to 50.0 (max is 10). Hyprland showed a Lua error about the range.
- After that `hyprctl binds | grep -c "^bind"` gave 14. No bind worked, no terminal. `hyprctl reload` restored 134 binds, `hyprctl configerrors` empty.
- Unknown: whether the error came at reload or at key press, whether autoreload fired, and the `configerrors` output in the 14-bind state.

Source findings (v0.57.2, `src/config/lua/`):
- Out-of-range `hl.config` does not throw. `LuaBindingsConfigRules.cpp` hlConfig calls `addError()` and continues. At runtime that only shows a "Runtime error in lua" notification. So the range error alone cannot drop binds.
- `ConfigManager.cpp` reload(): phase 1 checks syntax only. Phase 2 calls `clearBinds()`, reinits the Lua state, then runs the chunk with a 1500 ms watchdog (`LUA_TIMEOUT_CONFIG_RELOAD_MS`). A Lua error or timeout mid-chunk keeps the binds registered so far. No rollback.
- Emergency mode trips only when the bind registry is empty (`ConfigManager.cpp:744`). 14 binds means no emergency binds.
- Autoreload watches `m_configPaths`, rebuilt each reload from `require()` calls (`ConfigManager.cpp:76`, `:621`). A failed reload may leave modules unwatched. Not verified.
- Existing issues searched (open and closed): no duplicate. Closest is #16038 (emergency banner not dismissable), different problem.

Steps:
- [ ] Test the repro below in a nested Hyprland. If it shows partial binds, file it. If not, drop the repro and keep only the rollback request.
- [ ] Check whether editing the failed module triggers autoreload; add the result to the issue.
- [ ] Fill in `hyprctl systeminfo` and logs, then file. Do not push or post without asking the user.

Issue draft:
- Title: Lua config: a runtime error during reload leaves a partial bind set, with no rollback and no emergency mode
- Description: if a Lua reload fails partway, binds registered before the failure stay. Phase 2 clears binds, then runs the chunk. Emergency mode trips only at zero binds. User ends with a few binds, cannot open a terminal, no emergency binds.
- Repro, `hyprland.lua`: `hl.bind("SUPER + Q", hl.dsp.exec_cmd("kitty"))` then `require("rest")`.
- Repro, `rest.lua`: `hl.bind("SUPER + W", hl.dsp.window.close())`, then `error("boom")`, then `hl.bind("SUPER + E", hl.dsp.exec_cmd("kitty"))`.
- Run `hyprctl reload`, then `hyprctl binds`.
- Expected: a failed reload keeps the previous working binds, or emergency binds stay active whenever the reload had errors.
- Actual: only binds before the error exist, no emergency binds.
- Also: after fixing the file the binds were not restored until a manual `hyprctl reload`. Unknown whether autoreload fired; ask whether `m_configPaths` still watches the failed module.
- Version: Hyprland 0.57.2 (11cbc6c), NixOS.

## 10. Desktop fixes pending (shell, theme, hotspot)

Verify each item on the live session after `rebuild`, Super+R, and a log-out/in. Delete the item when verified.

### Wallpaper picker
- [ ] Rebuild the carousel so the curve is constant and continuous, not blocky.
- [ ] Fix scrolling: wheel and drag should move one card per step, with no jumps.
- [ ] Fix the empty space at the far left and right at the start and end of the list.
- [ ] Make it obvious which card is previewed and which is applied. Current rule: first click previews, second click applies.
- [ ] Needs a screenshot of the current state before the rebuild.

### Speed and smoothness
- [ ] Measure one slow case first: which widget, which action, how long.
- [ ] Remove redundant per-card animations in the wallpaper picker (width, height and opacity behaviours).
- [ ] Check the theme reload path (`theme.sh apply` and `reloadTheme`) for repeated work.
- [ ] Keep motion where it helps. Do not remove animations to fix stutter.

### Hotspot (after rebuild and log-out/in)
- [ ] Confirm the credentials row shows the current name and password.
- [ ] Confirm Save applies a new name and password, and the hotspot restarts.
- [ ] Confirm connected devices lists live clients, and Disconnect and Block work.
- [ ] Confirm the hotspot starts on channel 6 when the uplink is on a DFS channel (channel 64 failed).
- [ ] Confirm the Wi-Fi uplink reconnects after the hotspot starts.
- [ ] Decide whether to add a QR code and copy button like the Omarchy reference.

### Theme
- [ ] Verify Super+L cycles light, glass, dark.
- [ ] Verify wallpaper-kill and power-saver both switch to dark, and releasing them restores the previous mode.
- [ ] Verify `~/.config/wallust/theme.sh` exists after rebuild. Super+L and kill mode depend on it.
- [ ] Judge the glass and dark looks on screen. Text contrast was checked numerically only.
- [ ] Decide whether gaming mode should also use the dark theme.

### Uncommitted or unclear history
- [ ] `dotfiles/hypr/keybinds.lua`: uncommitted zoom clamp change that is not mine. Decide: keep or revert.
- [ ] Confirm only one Quickshell instance is running after Super+R.

### Visual consistency
- [ ] Review the typography shift: sizes 9 to 26 were mapped onto the new scale. Confirm the result is acceptable.
- [ ] Generic UI pass on the hotspot tab and the wallpaper picker, from screenshots.
