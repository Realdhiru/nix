---
title: Root Flake Topology
tags: [architecture, nix, flakes, dependency-management, overlays]
---

# Root Flake Topology

The primary entry point of the entire operating system configuration is `flake.nix` located at the root of `~/nix`.

This document outlines the dependency tree, input coordination, and output structure defining our NixOS system.

---

## 1. Input Dependency Architecture

Our `flake.nix` coordinates upstream Nixpkgs with curated community modules and self-hosted forks:

```nix
inputs = {
  # Core distribution channel:
  nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  # User environment manager:
  home-manager = {
    url = "github:nix-community/home-manager";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # Self-hosted binary forks and browser inputs:
  zen-browser.url = "github:Realdhiru/zen-browser-flake";
  helium.url = "github:oxcl/nix-flake-helium-browser";
  chatgpt.url = "github:Realdhiru/codex-flake";
  budslink.url = "github:Realdhiru/budslink-flake";
};
```

### The `inputs.nixpkgs.follows` Invariant
In a multi-flake configuration, each community input can declare its own `nixpkgs` dependency. If left unconfigured, Nix will evaluate multiple distinct versions of the Nixpkgs repository tree simultaneously.
- **Ramification**: Massive RAM overhead during evaluation, 10x slower build planning, and binary duplication in the Nix store.
- **Enforcement**: We strictly enforce `inputs.nixpkgs.follows = "nixpkgs"` on all compatible inputs, ensuring the entire system evaluates against a single, unified Nixpkgs closure.

---

## 2. Parameterization and User Identity

`modules/options.nix` declares `desktop.settings`, merged over `lib/defaults.nix` into the read-only `desktop.user`, which every module receives as the `user` argument. Identity (`username`, `name`, `homeDirectory`, `timeZone`) and machine facts (display refresh rate, audio input, platform profiles) are set under `desktop.settings` in `hosts/<host>/system.nix`.

Gaming tools, the OpenSnitch sandbox and the hotspot are always installed. `desktop.networkSandbox.allowedWindowsPrograms` lists Windows programs that may use the network. `desktop.gpu` selects video drivers (`none`, `intel`, `amd`, `nvidia`).

---

## 3. Output Derivations

- `nixosModules.default`: the whole desktop (system modules, overlays, Home Manager wiring). Set `desktop.settings` and the feature options in your own configuration.
- `nixosConfigurations.<host>`: one per directory in `hosts/`, built from `modules/default.nix` plus `hosts/<host>/system.nix`. `hosts/default` is the generic template that `scripts/bootstrap.sh` copies.
- `checks`: motion tokens, QML lint and regression guards.

## Related Nodes
- [[Flake Self-Hosting Architecture]]
- [[Host Configuration Anatomy]]
- [[Configuration File Ownership in This System]]
