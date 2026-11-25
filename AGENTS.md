# Antigravity Persistent Rules

Behavior rules only. The single always-loaded file for this repository.

## 1. Execution Lifecycle (Every Task)
1. **Diagnosis**: Root causes over duct tape—inspect schemas/logs first; check `hyprctl configerrors` on compositor edits.
2. **Implementation**: Change only what task names (low coupling, single domain owner, unidirectional state flow). No Python/Node in hot paths (Rust, C, bash, jq, awk, Bun only). No sleep/polling. Keep reloads minimal (QuickShell via IPC or `qs_manager.sh reload`). 1.5s GPU spacing between tests.
3. **Verification**: Paste raw command output proving fix. Finish with `nix flake check`; state whether `rebuild` is required.
4. **Docs Sync**: Proactively scan `docs/` (MOCs, system specs, ADRs, chronicle battle logs, tacit knowledge), `CHANGELOG.md`, and README to atomically update all affected docs without hardcoded file lists or reminders.

## 2. Hard Boundaries & Invariants
- **Speed & Scope**: Fast in one go; no benchmark/step sessions unless requested. Proactively report all observed errors and runtime failures immediately (never leave them out); do not touch adjacent issues.
- **Privacy & Safety**: Never inspect screen images, browser/chat/notes. Screenshots only if strictly vital (delete immediately). Never run/test lockscreen or delete in `~/Projects`.
- **Modes & State**: Never toggle Coffee Mode or user modes during work. State lives in `$XDG_STATE_HOME/desktop/`; cache in `~/.cache`.
- **Hold-to-Confirm & Power**: Never bypass hold-to-confirm or add instant tap/click triggers on hold widgets (network orbit cards, central core disconnect, power/logoff capsules); never execute session exits during tests.
- **Visuals & Motion**: Tokens only (Wallust palette, `Motion.qml`; no literal hex/radius/fonts). Contrast >= 4.5:1. Strict minimalism system-wide: never add shadows, borders, pills, media widgets, or alter font size/geometry without explicit instruction.
- **Audio & Media**: Maintain A2DP stereo (never HSP/HFP); enable automatic audio power-gating on idle (`suspendTimeout=5`) to eliminate analog amplifier floor noise.
- **Wallpaper**: Picker MUST center on and show active wallpaper on open. Fav toggle is strictly `\`.
- **Notifications & Keys**: 1–3 words via `notify-send -a "<App>"`. Keybinds: web `SUPER+ALT`, daily `SUPER+<k>`, secondary `SUPER+SHIFT+<k>`, service `SUPER+F<n>`.
- **Licensing & Git**: Copyleft (`GPL-3.0-or-later` desktop/dotfiles, `AGPL-3.0-or-later` web). Push ONLY when told. When user states a rule, add one concise line here immediately, deduplicate, and keep under ~40 lines.
- **Universal External Tools**: Standalone/extracted tools live in `~/Projects/<name>` as independent universal repos built for all Linux distros (POSIX C/Rust, standard `Makefile`, distro-agnostic install guides, `flake.nix`); import into NixOS strictly as external flake inputs (`github:Realdhiru/<name>`), never via local paths.
- **Universal Portability**: Zero hardcoded user/host paths in desktop/app configs; all apps, CEF/Electron, and gaming runners must run with universal hardware-accelerated defaults reproducible across any Linux distro, user, and GPU (Intel/AMD/Nvidia).

## 3. Router: When to Read Other Docs
- `docs/system.md`: Desktop architecture, QuickShell widgets, audio routing, wallpaper backend, power.
- `docs/11 - Personal Distro Chronicle/`: Narrative context, engineering philosophy, and real-world battle logs.
- `docs/tacit_knowledge.md`: Non-obvious bugs, crashes, udev/sysfs quirks, or Wayland/DRM edge cases.
- `hosts/<host>/PERSONAL.md`: Machine hardware quirks, display modes, power profiles, or intentional settings.
- `docs/decisions.md`: Historical architectural decision records (ADRs).
- `docs/monitors_troubleshooting.md`: External displays, docks, mirroring, or output resolution.
