# CHANGELOG

## Unreleased

- Power: Balanced on battery uses EPP balance_power, no HWP dyn boost, iGPU ≤1100 MHz; Power Saver uses `quiet`; Performance uses EPP performance; USB autosuspend on (webcam excluded); zram VM tuning.
- `rebuild "msg"` commits only after build + switch + health check; `sudo nixos-rebuild` needs a password.
- hypridle and battery-audit run as systemd user services; battery-audit waits on udev events instead of polling.
- Brave and OnlyOffice flags baked into the packages so launcher starts get them.
- Network popup no longer auto-connects Wi-Fi/Bluetooth (caused retry storms on failing saved networks); Wi-Fi failover makes one attempt per 120 s; SSIDs with `:` parse correctly.
- Mic: echo-cancel captures the built-in mic (Mic1) instead of the headset jack; mic-mute key toggles hardware + virtual sources so the LED stays in sync.
- QuickShell: calendar popup compiled again (duplicate handler, undefined process); network cache preload fixed (`FileView.text()`); duplicate color animations removed; durations/easings mapped to Motion tokens (+settle, intro) and enforced by flake check, which now also fails on double bindings; Timer widget sleeps to the next deadline when hidden; top-bar title marquee runs twice instead of forever; music EQ blur layers render only while visible; SysData polling subscriptions are idempotent; env-triggered lockscreen test unlock removed; debug logging stripped.
- Keys: hardware media keys, keyboard-backlight keys and the Fn display key are bound.
- fray comes from the `github:Realdhiru/fray` flake input instead of an imperative `nix profile` install.
- Overshoot easings replaced by Motion tokens; flake check fails on new ones. Dead Polkit QML removed. Weekly user-profile generation expiry.
- Network popup lists only in-range Wi-Fi/Bluetooth (saved/paired first, then signal), max 12 entries.
- NetworkPopup uses Motion tokens; intro 480 ms, hero 360 ms, settle 300 ms.
- Docs: removed philosophy/chronicle/showcase essays and Recent Updates; CHANGELOG trimmed to one-liners.
- Removed unused QML properties/functions (172 lines); Bluetooth pairing agent is a systemd user service (`bt-agent`); sleep loops in Bluetooth/wallpaper-search scripts replaced with event waits.
- Docs: decisions.md cut to one line per ADR; tacit_knowledge.md rewritten (9.5k -> 1.5k words).

Entries before 2026-12 are in git: `git show ac71bf1:CHANGELOG.md`.
