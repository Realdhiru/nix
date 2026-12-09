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

## 1. Audit (do first)

- [ ] Grep `~/nix` for hardcoded user name, home paths, host name, GPU vendor, ASUS-specific values.
- [ ] List every hit with file:line in a section below, then fix in step 2.
- [ ] List modules that are personal and must become optional: games/Lutris, `security.nix` sandbox, TLP tuning for ASUS, `~/Projects` references.

## 2. Host options layer

- [ ] Add a git-ignored `host.nix` for per-machine values: user name, host name, GPU, timezone, locale.
- [ ] Add a generic default host in `hosts/` that builds with no personal values.
- [ ] Replace all hits from the audit with options read from `host.nix`.
- [ ] Move ASUS Vivobook quirks into `hosts/` only.

## 3. Optional modules

- [ ] Make games/Lutris/Wine an opt-in module.
- [ ] Make the `security.nix` sandbox and `allowedWindowsPrograms` an opt-in module.
- [ ] Make hardware tuning (TLP, fan, audio) per-host, not global.
- [ ] Each module gets an enable option, default off unless required for the desktop.

## 4. Flake outputs

- [ ] Export `nixosModules.default` and `homeModules.default` so existing NixOS users can import the desktop.
- [ ] Export `nixosConfigurations.default` built from the generic host.
- [ ] Add a flake `templates.default` for new users.
- [ ] Commit `flake.lock`; tag releases.

## 5. Bootstrap script

- [ ] Write `scripts/bootstrap.sh` in bash.
- [ ] Steps: check running NixOS, clone repo, run `nixos-generate-config`, ask user/host/GPU, write `host.nix`, run `nixos-rebuild switch --flake`.
- [ ] Script only bootstraps. All other config stays declarative.
- [ ] No `curl | bash` in docs. Document `git clone` then run the script.
- [ ] Warn that the first build is slow.

## 6. Testing

- [ ] `nix flake check` passes on the generic host.
- [ ] `nixos-rebuild build-vm` boots the generic host to the desktop.
- [ ] Test bootstrap on a clean NixOS VM.
- [ ] Ask a second person or machine to test on non-ASUS hardware.

## 7. Support and maintenance

- [ ] Write a support matrix: Intel and AMD supported, NVIDIA experimental.
- [ ] Decide on a binary cache (Cachix) to avoid long first builds.
- [ ] Define a flake update routine: bump, test, tag.

## 8. Publishing

- [ ] Choose project name.
- [ ] README: screenshots, one-line description, install steps, support matrix.
- [ ] Check licenses: `GPL-3.0-or-later` for the desktop, per `~/CLAUDE.md`.
- [ ] Add CONTRIBUTING and issue templates.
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

## Audit results

(Empty. Fill in during step 1, remove items as step 2 fixes them.)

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
- [ ] `hyprlock`/`Lock.qml`: commit `64727ef` picked up animation removals and a layout change I did not make. Decide: restore or keep.
- [ ] `dotfiles/hypr/keybinds.lua`: uncommitted zoom clamp change that is not mine. Decide: keep or revert.
- [ ] Confirm only one Quickshell instance is running after Super+R.

### Visual consistency
- [ ] Review the typography shift: sizes 9 to 26 were mapped onto the new scale. Confirm the result is acceptable.
- [ ] Generic UI pass on the hotspot tab and the wallpaper picker, from screenshots.
