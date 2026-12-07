{
  description = "NixOS Hyprland Rice & Desktop Configuration";

  inputs = {
    # nixos-unstable: floating, no pins. 2026-08-16 the flake was pinned to
    # e2587ca as a TEMPORARY recovery measure for the i915 GPU-hang storm
    # (see docs/decisions.md); the pin has been removed. Newer nixpkgs,
    # kernels, Mesa, WezTerm are expected and welcome; rebuild()'s health
    # gate is the safety net, not a version lock.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:Realdhiru/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helium = {
      url = "github:oxcl/nix-flake-helium-browser";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    anifetch = {
      url = "github:Notenlish/anifetch";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Gamescope pinned to nixpkgs 47472570 (2026-02-03, gamescope 3.16.19).
    # Only gamescope comes from this snapshot; everything else follows
    # nixos-unstable. Retest unpinned when convenient (unstable ships 3.17.0 as
    # of 2026-12): `nix run nixpkgs#gamescope -- -- vkcube` under Hyprland.
    # Reason: gamescope 3.16.30/3.16.31 + Hyprland never map the gamescope
    # output window after gamescope's own initial unmap (it waits for an
    # xdg-shell configure Hyprland never sends) — game launches hang for
    # ~1 minute with audio-only, no video (ValveSoftware/gamescope#2439,
    # Hyprland #16411; upstream PR #2440 does not fix Hyprland; gamescope
    # 3.16.29 and earlier are unaffected and were working here for months).
    gamescope-pkgs.url = "github:NixOS/nixpkgs/47472570b1e607482890801aeaf29bfb749884f6";

    # Standalone repo: ~/Projects/flakes/codex-flake.
    chatgpt = {
      url = "github:Realdhiru/codex-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Standalone repo: ~/Projects/fray (AI stem separation CLI/TUI).
    fray = {
      url = "github:Realdhiru/fray";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Standalone repo: https://github.com/Realdhiru/acapellaminus (LADSPA vocal reduction).
    acapellaminus = {
      url = "github:Realdhiru/acapellaminus";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Standalone repo: https://github.com/Realdhiru/budslink-flake.
    budslink = {
      url = "github:Realdhiru/budslink-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

  };

  outputs = inputs@{ nixpkgs, home-manager, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      user = import ./user.nix;
      hostEntries = builtins.readDir ./hosts;
      hostNames = builtins.filter (name: hostEntries.${name} == "directory")
        (builtins.attrNames hostEntries);
      mkConfiguration = hostName:
        let
          hostDir = ./hosts + "/${hostName}";
          systemModule = hostDir + "/system.nix";
          hardwareModule = hostDir + "/hardware-configuration.nix";
        in
        if !(builtins.pathExists systemModule) || !(builtins.pathExists hardwareModule) then
          throw "Host '${hostName}' is missing system.nix or hardware-configuration.nix. Ensure hosts/${hostName}/hardware-configuration.nix exists."
        else nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs user; };
          modules = [
            ({ inputs, ... }: {
              nixpkgs.hostPlatform = system;
              nixpkgs.overlays = [
                (_final: prev: {
                  buuf-nestort-icon-theme = prev.callPackage ./pkgs/buuf-nestort.nix { };
                  hypr-kdeconnect-portal = prev.callPackage ./pkgs/hypr-kdeconnect-portal.nix { };
                  gameclean = prev.callPackage ./pkgs/gameclean.nix { };
                  tesseract-fast = prev.callPackage ./pkgs/tesseract-fast.nix { };
                  ladspa-spectral-karaoke = inputs.acapellaminus.packages.${prev.stdenv.hostPlatform.system}.default;
                  focustime = prev.callPackage ./pkgs/focustime.nix { };
                  pcmanfm-qt = prev.pcmanfm-qt.overrideAttrs (old: {
                    patches = (old.patches or [ ]) ++ [ ./pkgs/pcmanfm-qt-appid.patch ];
                  });
                } // (
                  let
                    patchFHS = orig:
                      let
                        wrapped = args:
                          orig (
                            if builtins.isFunction args then
                              (finalAttrs: (args finalAttrs) // { dieWithParent = false; })
                            else
                              args // { dieWithParent = false; }
                          );
                      in prev.lib.makeOverridable wrapped;
                  in {
                    buildFHSEnv = patchFHS prev.buildFHSEnv;
                    buildFHSEnvChroot = patchFHS prev.buildFHSEnvChroot;
                  }
                ))
                (final: _prev: {
                  gamescope = inputs.gamescope-pkgs.legacyPackages.${final.stdenv.hostPlatform.system}.gamescope;
                })
                inputs.chatgpt.overlays.default
                inputs.budslink.overlays.default
              ];
            })
            systemModule
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.backupFileExtension = "hm-backup";
              home-manager.extraSpecialArgs = { inherit inputs user; };
              home-manager.sharedModules = [ ];
              home-manager.users.${user.username} = import ./home.nix;
            }
          ];
        };
      motion-tokens = import ./dotfiles/hypr/motion-tokens.nix;
      motion-gen = import ./lib/motion-gen.nix { inherit (pkgs) lib; };
    in {
    nixosConfigurations = builtins.listToAttrs (map (hostName: {
      name = hostName;
      value = mkConfiguration hostName;
    }) hostNames);

    checks = {
      ${system} = {
        motion-tokens = pkgs.runCommandLocal "motion-tokens" { } ''
          cmp ${pkgs.writeText "motion.lua.generated" (motion-gen.motionLua motion-tokens)} ${./dotfiles/hypr/motion.lua}
          cmp ${pkgs.writeText "Motion.qml.generated" (motion-gen.motionQml motion-tokens)} ${./dotfiles/hypr/scripts/quickshell/Motion.qml}
          mkdir -p "$out"
        '';
        qml-lint = pkgs.runCommandLocal "qml-lint" { } ''
          QT_QML=${pkgs.qt6.qtdeclarative}/lib/qt-6/qml
          QS_QML=${pkgs.quickshell}/lib/qt-6/qml
          QMLLINT=${pkgs.qt6.qtdeclarative}/bin/qmllint
          QML_SOURCE=${./dotfiles/hypr/scripts/quickshell}
          mkdir -p src
          while IFS= read -r file; do
            rel=$(printf '%s\n' "$file" | sed "s#^$QML_SOURCE/##")
            mkdir -p "src/$(dirname "$rel")"
            cp "$file" "src/$rel"
          done < <(find ${./dotfiles/hypr/scripts/quickshell} -type f ! -name 'Lock.qml')
          fail=0
          while IFS= read -r f; do
            echo "qmllint: ''${f#src/}"
            if lintout=$("$QMLLINT" -I "$QT_QML" -I "$QS_QML" "$f" 2>&1); then
              if printf '%s\n' "$lintout" | grep -q "unknown attached property scope"; then
                echo "FAIL: unresolved attached property in ''${f#src/}:"
                printf '%s\n' "$lintout" | grep "unknown attached property scope"
                fail=1
              fi
            else
              echo "FAIL: qmllint exited non-zero on ''${f#src/}:"
              printf '%s\n' "$lintout" | tail -20
              fail=1
            fi
          done < <(find src -name '*.qml' -type f ! -name 'Lock.qml' | sort)
          echo "motion-check: animation durations < 1250 ms and easings must use Motion.qml tokens"
          echo "  (PauseAnimation gaps and >= 1250 ms loop/progress periods may stay literal)"
          while IFS= read -r f; do
            case "''${f}" in
              */Motion.qml) continue ;;
            esac
            if grep -nE 'duration[[:space:]]*:[[:space:]]*[0-9]+' "''${f}" | grep -v PauseAnimation \
                | awk '{ if (match($0, /duration[[:space:]]*:[[:space:]]*[0-9]+/)) { v = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", v); if (v + 0 > 0 && v + 0 < 1250) { print; bad = 1 } } } END { exit !bad }'; then
              echo "FAIL: literal animation duration in ''${f#src/} (use Motion.*Ms)"
              fail=1
            fi
            if grep -nE 'Easing\.[A-Za-z]+' "''${f}" | grep -v 'Easing\.Bezier'; then
              echo "FAIL: raw easing in ''${f#src/} (use Motion.*Easing)"
              fail=1
            fi
          done < <(find src -name '*.qml' -type f ! -name 'Lock.qml' | sort)
          echo "binding-check: a property/handler bound twice on one object breaks the whole component"
          # qmllint does not report this ("Property value set multiple times" only appears at runtime).
          while IFS= read -r f; do
            awk '
              BEGIN { d = 0 }
              {
                line = $0; sub(/\/\/.*/, "", line)
                if (match(line, /^[ \t]*[A-Za-z_][A-Za-z0-9_.]*[ \t]*:/) && line !~ /^[ \t]*(case|default)[ \t:]/) {
                  k = substr(line, RSTART, RLENGTH); gsub(/[ \t:]/, "", k)
                  key = obj[d] SUBSEP k
                  if (key in seen) { print FILENAME ":" NR ": " k " bound twice (first at line " seen[key] ")"; bad = 1 }
                  seen[key] = NR
                }
                n = split(line, c, "")
                for (i = 1; i <= n; i++) { if (c[i] == "{") { d++; obj[d] = NR "." i } else if (c[i] == "}") d-- }
              }
              END { exit bad }
            ' "$f" || fail=1
          done < <(find src -name '*.qml' -type f | sort)
          echo "overshoot-check: Back/Elastic/Bounce easings are banned (use Motion.qml tokens)"
          if grep -rnE 'Easing\.(In|Out|InOut|OutIn)(Back|Elastic|Bounce)|easing\.(overshoot|amplitude)' src --include='*.qml'; then
            echo "FAIL: overshoot easing found"
            fail=1
          fi
          mkdir -p "$out"
          exit "$fail"
        '';
        regression-guards = pkgs.runCommandLocal "regression-guards" { } ''
          mkdir -p dotfiles scripts
          DOTFILES_SOURCE=${./dotfiles}
          while IFS= read -r file; do
            rel=$(printf '%s\n' "$file" | sed "s#^$DOTFILES_SOURCE/##")
            mkdir -p "dotfiles/$(dirname "$rel")"
            cp "$file" "dotfiles/$rel"
          done < <(find ${./dotfiles} -type f ! -path '*/quickshell/Lock.qml')
          cp -r ${./scripts} scripts
          fail=0

          echo "Guard 1: hyprctl reload outside reload.sh"
          while IFS= read -r line; do
            file=$(printf '%s\n' "$line" | cut -d: -f1)
            case "$file" in
              dotfiles/hypr/scripts/reload.sh) ;;
              *)
                echo "FAIL: Unauthorized hyprctl reload found in $file"
                fail=1
                ;;
            esac
          done < <(grep -rn "hyprctl reload" dotfiles/ 2>/dev/null || true)

          echo "Guard 2: sleep in QML files and unauthorized scripts"
          while IFS= read -r f; do
            if grep -nE 'sleep[[:space:]]+[0-9]' "$f" 2>/dev/null; then
              echo "FAIL: Unauthorized sleep found in QML file $f"
              fail=1
            fi
          done < <(find dotfiles/hypr/scripts/quickshell -name '*.qml' ! -name 'Lock.qml')

          # Allowed: hardware/daemon settle delays, systemd-inhibit sleep infinity, test harnesses.
          while IFS= read -r line; do
            f=$(printf '%s\n' "$line" | cut -d: -f1)
            case "$f" in
              dotfiles/hypr/scripts/battery_audit.sh|\
              dotfiles/hypr/scripts/fix_audio.sh|\
              dotfiles/hypr/scripts/fuzzel_menu.sh|\
              dotfiles/hypr/scripts/pw-broadcast|\
              dotfiles/hypr/scripts/qs_manager.sh|\
              dotfiles/hypr/scripts/quickshell/music/music_info.sh|\
              dotfiles/hypr/scripts/quickshell/music/player_control.sh|\
              dotfiles/hypr/scripts/quickshell/network/bluetooth_panel_logic.sh|\
              dotfiles/hypr/scripts/quickshell/network/bt_agent.sh|\
              dotfiles/hypr/scripts/quickshell/restore_state.sh|\
              dotfiles/hypr/scripts/reload.sh|\
              dotfiles/hypr/scripts/rotate_display.sh|\
              dotfiles/wallpaper/backend/ddg_search.sh|\
              dotfiles/wallpaper/backend/ensure_awww.sh|\
              dotfiles/wallpaper/backend/set.sh|\
              dotfiles/wallpaper/backend/watcher.sh|\
              */health-check.sh|\
              */selftest-modes.sh) ;;
              *)
                echo "FAIL: Unauthorized sleep found in $f"
                fail=1
                ;;
            esac
          done < <(grep -rnE 'sleep[[:space:]]+[0-9]' dotfiles/ scripts/ 2>/dev/null || true)

          echo "Guard 3: Python or Node in owned codebase"
          if grep -rnE '^#![[:space:]]*/usr/bin/(env[[:space:]]+)?(python|node)' dotfiles/ scripts/ 2>/dev/null; then
            echo "FAIL: Python or Node shebang found in owned codebase"
            fail=1
          fi
          if find dotfiles/ scripts/ -name '*.py' | grep -q .; then
            echo "FAIL: Python script found in owned codebase"
            fail=1
          fi

          echo "Guard 3a: Inline Python or Node invocations"
          inline_hits=$(grep -rnE '(^|[;&|][[:space:]]*|[[:space:]])(python([0-9.]+)?|node(js)?)[[:space:]]+[^[:space:]]' \
            dotfiles/ scripts/ --include='*.sh' --include='*.qml' --include='*.lua' --include='*.js' 2>/dev/null \
            | grep -vE ':[0-9]+:[[:space:]]*(#|//|/\*|\*)' || true)
          if [ -n "$inline_hits" ]; then
            while IFS= read -r hit; do
              file="''${hit%%:*}"
              remainder="''${hit#*:}"
              line="''${remainder%%:*}"
              source="''${remainder#*:}"
              case "$file" in
                dotfiles/wallpaper/backend/watcher.sh|dotfiles/hypr/scripts/quickshell/wallpaper/WallpaperPicker.qml)
                  if [[ "$source" =~ python3[[:space:]].*auto_organize\.py ]]; then
                    echo "ALLOW: guarded external wallpaper auto_organize.py call at $file:$line (user decision)"
                  else
                    echo "FAIL: Python/Node invocation outside the external wallpaper organizer at $file:$line"
                    fail=1
                  fi
                  ;;
                *)
                  echo "FAIL: Python/Node invocation in owned code at $file:$line"
                  fail=1
                  ;;
              esac
            done <<< "$inline_hits"
          fi

          echo "Guard 4: pkill or systemctl start/stop in QML"
          while IFS= read -r f; do
            if grep -nE '(pkill|systemctl[[:space:]]+(start|stop))' "$f" 2>/dev/null; then
              echo "FAIL: pkill or systemctl start/stop found in $f"
              fail=1
            fi
          done < <(find dotfiles/hypr/scripts/quickshell -name '*.qml' ! -name 'Lock.qml')

          echo "Guard 5: sysfs battery reads in QML"
          while IFS= read -r f; do
            if grep -n 'sys/class/power_supply' "$f" 2>/dev/null; then
              echo "FAIL: sysfs battery read found in $f"
              fail=1
            fi
          done < <(find dotfiles/hypr/scripts/quickshell -name '*.qml' ! -name 'Lock.qml')

          echo "Guard 6: bursts or retries for state settling"
          while IFS= read -r line; do
            echo "FAIL: State settling burst/retry found: $line"
            fail=1
          done < <(grep -rnE '(batterySettleTimer|_triggerBatteryBurst|settleTimer)' dotfiles/ scripts/ 2>/dev/null || true)

          echo "Guard 7: symlink shims in desktop scripts"
          while IFS= read -r line; do
            f=$(printf '%s\n' "$line" | cut -d: -f1)
            case "$f" in
              dotfiles/wallpaper/backend/thumbnail.sh|\
              */health-check.sh) ;;
              *)
                echo "FAIL: Symlink shim found in $f: $line"
                fail=1
                ;;
            esac
          done < <(grep -rnE 'ln -s' dotfiles/ scripts/ 2>/dev/null || true)

          echo "Guard 8: hardcoded /run/current-system/sw/bin/* paths in dotfiles"
          while IFS= read -r line; do
            echo "FAIL: Hardcoded system path found in dotfiles: $line"
            fail=1
          done < <(grep -rnE '/run/current-system/sw/bin' dotfiles/ 2>/dev/null || true)

          echo "Guard 9: persistent state paths under ~/.cache"
          if grep -rnE '(\~|\$HOME)/\.cache/(quickshell/state\.json|modes/|power/profile|idle_inhibit|wallpaper_kill_throttle|gaming_mode|wallpaper_killed)' dotfiles/ 2>/dev/null; then
            echo "FAIL: persistent state path under ~/.cache found"
            fail=1
          fi

          echo "Guard 10: plaintext secrets or tracked API key files"
          if [ -f dotfiles/secrets/openweather.json ]; then
            echo "FAIL: openweather.json must not be tracked in git"
            fail=1
          fi
          if grep -rnE '(weatherApiKey|openweather.*api\.openweathermap\.org/data/2\.5/weather\?appid=[a-f0-9]{32})' dotfiles/ 2>/dev/null; then
            echo "FAIL: hardcoded weather API token found in dotfiles"
            fail=1
          fi

          echo "Guard 11: duplicate keybinds in keybinds.lua"
          if ! awk '
            /hl\.define_submap/ { in_submap = 1 }
            /hl\.bind\(/ {
              if (match($0, /hl\.bind\(([^,]+)/)) {
                key = substr($0, RSTART + 8, RLENGTH - 8)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
                scope = in_submap ? "submap" : "root"
                mode = (/release[[:space:]]*=[[:space:]]*true/) ? "release" : "press"
                seen[scope ":" mode ":" key]++
                if (seen[scope ":" mode ":" key] > 1) {
                  print "Duplicate bind in " scope " (" mode "): " key
                  dup = 1
                }
              }
            }
            /end\)/ { in_submap = 0 }
            END { exit dup }
          ' dotfiles/hypr/keybinds.lua; then
            echo "FAIL: duplicate keybind definition found in keybinds.lua"
            fail=1
          fi

          echo "Guard 12: broken symlinks in dotfiles"
          while IFS= read -r link; do
            if [ ! -e "$link" ]; then
              echo "FAIL: Broken symlink found in dotfiles: $link -> $(readlink "$link")"
              fail=1
            fi
          done < <(find dotfiles/ -type l)

          mkdir -p "$out"
          exit "$fail"
        '';
      };
    };
  };
}
