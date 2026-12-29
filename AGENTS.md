# Agent Rules for ~/nix

Behavior rules for this repository; the single always-loaded file. Machine-wide rules: `~/.agent_instructions.md`.
`~/nix` is a **public, portable multi-user NixOS distro** — never add personal apps, hardware quirks, hostnames, paths, or private notes here (all personal tweaks belong in `~/user.<username>/`).
Token economy: read narrowly (`grep -n`, line ranges), act without narrating, reply in ≤ 10 lines, and write docs/comments as plain one-fact lines (full rules: `~/.agent_instructions.md` §2).
Docs can lag the code: when they disagree, trust code + live state and fix the doc.

## 1. Every Task
1. **Diagnose**: Root cause before edits. Read logs, sysfs and existing usages; run `hyprctl configerrors` after compositor edits; check `hyprctl getoption` before using a Hyprland option.
2. **Implement**: Change only what the task names (single owner per domain, unidirectional state). Rust, C, bash, jq, awk, Bun only; no Python/Node. No sleep/polling; event signals only. Reload QuickShell via `qs_manager.sh reload`, never `hyprctl reload` outside `reload.sh`. Leave 1.5 s between GPU-heavy tests.
3. **Verify**: Paste raw output. Run `nix flake check` and `nix build --no-link .#nixosConfigurations.default.config.system.build.toplevel` (and in `~/user.<name>` when modifying personal config). Then tell the user to run `rebuild "message"` (sudo asks for their password; agents cannot switch generations).
4. **Docs**: Fix only doc lines your change made false (`grep -rn` for the old fact), editing in place. Add one CHANGELOG line. No new doc files, sections or narratives.

## 2. Invariants
- **Priorities**: Longest battery in Balanced/Power Saver, full speed in Performance, zero hangs/lag. TLP is the only power-profile writer (`modules/system/power.nix`, defaults in `lib/defaults.nix`, per-host overrides in `~/user.<name>/hardware.nix`).
- **Privacy & Safety**: Never read browser/chat/notes/screen images. Never run/test the lockscreen, toggle Coffee/user modes, run session exits, or bypass hold-to-confirm widgets.
- **State**: Persistent state in `$DESKTOP_STATE_DIR` (`~/.local/state/desktop`); `~/.cache` only for regenerable data.
- **Visuals**: Wallust palette + `Motion.qml` tokens only (no literal hex/durations/easings; no Back/Elastic/Bounce — flake check fails on them). Contrast ≥ 4.5:1. Never override shared surface/opacity tokens per widget; change look only in `Theme.qml`/`Design.qml`/`Config.qml`/`theme.sh` after asking. No new shadows, borders, pills or media widgets; don't change fonts/geometry unasked.
- **Audio**: A2DP stereo only (never HSP/HFP); idle power-gating `suspendTimeout=5`.
- **Wallpaper**: Picker opens centered on the active wallpaper; favorite toggle is `\`. Never auto-pause video wallpapers. Library lives in `~/Pictures/Wallpapers/db` (`backend/ingest.sh` renames and moves new files there as `<theme>-<name>`; theme comes from `backend/colortheme.awk`). Search downloads live untouched in `~/Pictures/Wallpapers/downloads` (override `$WALLPAPER_DOWNLOADS_DIR`), skipped by `ingest.sh`, `watcher.sh`, and `thumbnail.sh`.
- **Animations**: The music record and `af` show clips from `$ANIMATIONS_DIR` (`~/Pictures/animations`, defaulting to `dotfiles/animations` and overridable per user via `animationsSource`) with no mouse interaction. The last stop of the cycle is a round audio spectrum (`music/ascii_disc.frag`, cava bands, only while it shows); clips change through an ASCII dissolve. Add no other generated art.
- **Notifications & Keys**: 1–3 words via `notify-send -a "<App>"`. Keybinds: web `SUPER+ALT`, daily `SUPER+<k>`, secondary `SUPER+SHIFT+<k>`, service `SUPER+F<n>`. Check live `hyprctl binds -j` before adding binds (personal binds live in `~/user.<name>/`).
- **Git**: `rebuild "message"` stages everything, builds, switches, health-checks, and commits only on success. Never push unless asked.
- **Licensing**: `GPL-3.0-or-later` (desktop/dotfiles), `AGPL-3.0-or-later` (web).
- **External tools**: Standalone tools live in `~/Projects/<name>` as distro-agnostic repos (Makefile + `flake.nix`) and are imported here only as `github:Realdhiru/<name>` flake inputs, never local paths.
- **Portability**: No hardcoded user/host paths; read `user` values (`lib/defaults.nix` plus `desktop.settings`) or env (`$TERMINAL`, `$BROWSER`, `$EDITOR`). Hardware acceleration must work on Intel/AMD/Nvidia.
- **New rules**: When the user states a rule, add one concise line here, deduplicated, keeping this file short.

## 3. Where to Look (grep these; never read them whole — system.md alone is ~10k tokens)
- `docs/system.md` — architecture, widgets, audio, wallpaper, power, hardware quirks.
- `~/user.<name>/PERSONAL.md` — this machine's hardware facts and intentional settings (outside the distro repo).
- `docs/flow.md` — rebuild, rollback, recovery.
