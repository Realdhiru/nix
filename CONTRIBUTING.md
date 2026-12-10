# Contributing

- Run `nix flake check` before opening a pull request.
- For Nix changes, also build one host: `nix build --no-link .#nixosConfigurations.default.config.system.build.toplevel`.
- Keep machine facts in `hosts/<host>/`. No user names, home paths or GPU vendors in `modules/`.
- Colours come from Wallust tokens and motion from `Motion.qml` tokens. See `AGENTS.md` for all rules.
- Languages: Rust, C, bash, jq, awk, Bun. No Python or Node.js.
- One change per pull request. One line in `CHANGELOG.md`.
- Licence: `GPL-3.0-or-later`.
