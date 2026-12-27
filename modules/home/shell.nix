{ inputs, pkgs, ... }:

{
  # anifetch backs the af() zsh function below.
  home.packages = [
    (inputs.anifetch.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (_: {
      dontCheckPythonMetadata = true;
    }))
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    completionInit = ''
      # Fast path (-C) reuses the dump; it is regenerated when older than 24h or
      # when fpath changed (new packages ship new completions).
      autoload -Uz compinit
      _zdump="$HOME/.zcompdump"
      _zstale=( $_zdump(N.mh+24) )
      if [[ -s $_zdump && $#_zstale -eq 0 && "$(<$_zdump.fpath)" == "''${(j.:.)fpath}" ]] 2>/dev/null; then
        compinit -C -d "$_zdump"
      else
        compinit -d "$_zdump"
        print -r -- "''${(j.:.)fpath}" >| "$_zdump.fpath"
        { zcompile "$_zdump" } &!
      fi
      unset _zdump _zstale
    '';

    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    history = {
      size = 50000;
      save = 50000;
      path = "$HOME/.zsh_history";
      share = true;
      extended = true;
    };

    historySubstringSearch.enable = true;

    plugins = [
      {
        name = "fzf-tab";
        src = pkgs.zsh-fzf-tab;
        file = "share/fzf-tab/fzf-tab.plugin.zsh";
      }
    ];

    initContent = ''
      # Suppress Zsh reverse-video '%' end-of-line mark on terminal launch
      PROMPT_EOL_MARK=""

      # Rebuild safety policy (2026-08-16 i915 incident, docs/system.md):
      #   record current generation -> BUILD (no activation on failure) ->
      #   switch -> health gate -> auto-rollback on critical checks.
      # The bad generation is NEVER deleted: it stays selectable in the
      # profile and bootable via bootctl. See docs/flow.md §5–7.
      # Usage: rebuild "commit message"
      # Stages everything (flakes only see tracked files), builds, switches,
      # runs the health gate, and commits ONLY after the gate passes. A failed
      # build or a rolled-back switch leaves the changes staged, uncommitted.
      rebuild() {
        local flake_dir distro_dir has_split=0 distro_dirty=0
        distro_dir="''${NIX_CONFIG_DIR:-$HOME/nix}"
        flake_dir="''${NIX_PERSONAL_DIR:-}"
        if [ -z "$flake_dir" ] && [ -f "$HOME/user.$USER/flake.nix" ]; then
          flake_dir="$HOME/user.$USER"
        fi
        flake_dir="''${flake_dir:-$distro_dir}"
        [ "$flake_dir" != "$distro_dir" ] && has_split=1
        cd "$flake_dir" || return

        # Stage both repos so flakes see new files; never commit until health-check passes.
        if [ "$has_split" -eq 1 ] && [ -d "$distro_dir/.git" ]; then
          git -C "$distro_dir" add -A || return
          git -C "$distro_dir" diff --cached --quiet || distro_dirty=1
        fi
        if [ -d "$flake_dir/.git" ]; then
          git -C "$flake_dir" add -A || return
        fi

        # If distro is clean but flake.lock lags HEAD (or holds a dirtyRev), lock cleanly now.
        if [ "$has_split" -eq 1 ] && [ "$distro_dirty" -eq 0 ] && [ -f "$flake_dir/flake.lock" ] && [ -d "$distro_dir/.git" ]; then
          local lock_rev head_rev
          lock_rev=$(jq -r '.nodes.distro.locked.rev // ""' "$flake_dir/flake.lock")
          head_rev=$(git -C "$distro_dir" rev-parse HEAD)
          if [ "$lock_rev" != "$head_rev" ]; then
            nix flake update distro || return
            [ -d "$flake_dir/.git" ] && git -C "$flake_dir" add -A || return
          fi
        fi

        local start gen flake_ref
        local -a switch_args
        start=$(date -Is)
        gen=$(readlink /nix/var/nix/profiles/system)
        flake_ref="git+file://$PWD''${NIX_CONFIG_HOST:+#$NIX_CONFIG_HOST}"
        switch_args=(--flake "$flake_ref")
        # Test uncommitted distro edits via override instead of writing a dirtyRev into flake.lock.
        if [ "$distro_dirty" -eq 1 ]; then
          switch_args+=(--no-write-lock-file --override-input distro "git+file://$distro_dir")
        fi

        mkdir -p "$HOME/.cache"
        printf '%s %s\n' "$start" "$gen" >> "$HOME/.cache/nix_rebuild_log"

        # Single switch call: evaluates once, activates only if the build succeeds.
        if ! sudo nixos-rebuild switch "''${switch_args[@]}"; then
          echo "REBUILD FAILED — still on generation $gen. Changes left staged, not committed."
          echo "Manual recovery: $distro_dir/docs/flow.md §7"
          return 1
        fi
        local new_gen
        new_gen=$(readlink /nix/var/nix/profiles/system)

        "$distro_dir/scripts/health-check.sh" "$start"
        local hc=$?
        if [ $hc -eq 0 ] || [ $hc -eq 2 ]; then
          if [ $hc -eq 0 ]; then
            echo "Rebuild OK: generation $new_gen (previous known-good: $gen)"
          else
            echo "Rebuild: generation $new_gen active WITH WARNINGS (see log above)."
          fi

          local user_msg="$*" distro_msg="" flake_msg=""
          if [ "$distro_dirty" -eq 1 ]; then
            distro_msg="$user_msg"
            if [ -z "$distro_msg" ]; then
              distro_msg="Update $(git -C "$distro_dir" diff --cached --name-only | sed 's#.*/##' | sort -u | head -6 | paste -sd ',' - | sed 's/,/, /g')"
            fi
            git -C "$distro_dir" commit -q -m "$distro_msg" && echo "Committed ($distro_dir): $distro_msg"
            # Distro now has a real commit SHA; lock flake.lock cleanly (no --allow-dirty-locks).
            if [ -f "$flake_dir/flake.lock" ]; then
              nix flake update distro || return
              [ -d "$flake_dir/.git" ] && git -C "$flake_dir" add -A || return
            fi
          fi

          if [ -d "$flake_dir/.git" ] && ! git -C "$flake_dir" diff --cached --quiet; then
            flake_msg="$user_msg"
            if [ -z "$flake_msg" ]; then
              if [ -n "$distro_msg" ] && [ "$(git -C "$flake_dir" diff --cached --name-only)" = "flake.lock" ]; then
                flake_msg="Sync distro: $distro_msg"
              else
                flake_msg="Update $(git -C "$flake_dir" diff --cached --name-only | sed 's#.*/##' | sort -u | head -6 | paste -sd ',' - | sed 's/,/, /g')"
              fi
            fi
            [ -n "$flake_msg" ] && git -C "$flake_dir" commit -q -m "$flake_msg" && echo "Committed ($flake_dir): $flake_msg"
          fi
          check-updates
        else
          echo "=== CRITICAL health-check failure — auto-rollback ==="
          if sudo nixos-rebuild switch --rollback --flake "$flake_ref"; then
            local restored
            restored=$(readlink /nix/var/nix/profiles/system)
            if [ "$restored" = "$gen" ]; then
              echo "Rollback verified: generation $restored restored."
            else
              echo "NOTE: profile is at $restored, expected $gen — inspect manually."
            fi
          else
            echo "ROLLBACK COMMAND FAILED — manual: sudo nixos-rebuild switch --rollback --flake $flake_ref"
          fi
          echo "Changes left staged, not committed."
          echo "Failed generation: $new_gen (kept — still selectable/bootable)"
          echo "Restored generation: $(readlink /nix/var/nix/profiles/system)"
          echo "Health report: $(ls -t "$HOME"/.cache/nix_health_*.log 2>/dev/null | head -1)"
          echo "Investigate: journalctl -k --since '$start' | grep -iE 'GPU HANG|call trace'"
          echo "Docs: $distro_dir/docs/flow.md §5–7"
          return 1
        fi
      }

      check-updates() {
        local lock_dir="''${NIX_PERSONAL_DIR:-}"
        if [ -z "$lock_dir" ] && [ -f "$HOME/user.$USER/flake.nix" ]; then
          lock_dir="$HOME/user.$USER"
        fi
        local lock="''${lock_dir:-''${NIX_CONFIG_DIR:-$HOME/nix}}/flake.lock"
        [ -f "$lock" ] || return 0
        bash -s -- "$lock" <<'EOF'
          tmp=$(mktemp -d) || exit 0
          trap 'rm -rf "$tmp"' EXIT
          while IFS=$'\t' read -r name owner repo ref rev; do
            (
              sha=$(curl -fsSL --max-time 3 -H "Accept: application/vnd.github.sha" \
                "https://api.github.com/repos/$owner/$repo/commits/$ref" 2>/dev/null) || exit 0
              [ -n "$sha" ] || exit 0
              : > "$tmp/$name.ok"
              [ "$sha" != "$rev" ] && echo "$name" > "$tmp/$name.out"
            ) &
          done < <(jq -r '
            .nodes.root.inputs as $r | .nodes as $n |
            $r | to_entries[] | select((.value | type) == "string") |
            ($n[.value]) as $node |
            select($node.locked.type == "github" and ($node.original.rev == null)) |
            "\(.key)\t\($node.locked.owner)\t\($node.locked.repo)\t\($node.original.ref // "HEAD")\t\($node.locked.rev)"
          ' "$1")
          wait
          ok=$(find "$tmp" -name '*.ok' | wc -l)
          (( ok > 0 )) || exit 0
          names=$(cat "$tmp"/*.out 2>/dev/null | sort | paste -sd, - | sed 's/,/, /g')
          out=$(find "$tmp" -name '*.out' | wc -l)
          if (( out > 0 )); then
            echo "Updates available: $out/$ok ($names) — run 'update'"
          else
            echo "Up to date ($ok/$ok flake inputs)."
          fi
      EOF
      }

      update() {
        local distro_dir="''${NIX_CONFIG_DIR:-$HOME/nix}"
        local flake_dir="''${NIX_PERSONAL_DIR:-}"
        if [ -z "$flake_dir" ] && [ -f "$HOME/user.$USER/flake.nix" ]; then
          flake_dir="$HOME/user.$USER"
        fi
        flake_dir="''${flake_dir:-$distro_dir}"

        if [ -d "$distro_dir/.git" ]; then
          if git -C "$distro_dir" diff --quiet && git -C "$distro_dir" diff --cached --quiet; then
            git -C "$distro_dir" pull --ff-only || return
          else
            echo "update: $distro_dir has local changes; skipping upstream pull."
          fi
        fi

        cd "$flake_dir" || return
        if [ "$flake_dir" != "$distro_dir" ] && [ -d "$flake_dir/.git" ] && git -C "$flake_dir" remote get-url origin >/dev/null 2>&1; then
          git pull --ff-only || return
        fi
        nix flake update || return

        rebuild "Update flake inputs"
      }

      clean() {
        # 14d window keeps the previous generation bootable/rollbackable
        # (nix.gc automatic weekly is also --delete-older-than 14d).
        sudo nix-collect-garbage --delete-older-than 14d
      }

      pin-stable() {
        local target
        local gen_name
        if [ -n "$1" ]; then
          if [ -e "/nix/var/nix/profiles/system-$1-link" ]; then
            target=$(readlink -f "/nix/var/nix/profiles/system-$1-link")
            gen_name="system-$1-link"
          else
            echo "Generation $1 not found in /nix/var/nix/profiles/"
            return 1
          fi
        else
          target=$(readlink -f /nix/var/nix/profiles/system)
          gen_name=$(basename "$(readlink /nix/var/nix/profiles/system)")
        fi

        sudo mkdir -p /nix/var/nix/gcroots
        sudo ln -sf "$target" /nix/var/nix/gcroots/boot-stable
        echo "✓ Pinned $gen_name as stable (/nix/var/nix/gcroots/boot-stable)"
        echo "  This generation will never be deleted by nix-collect-garbage."
        echo "  All other generations remain visible and bootable."
      }

      gens() {
        local active
        active=$(basename "$(readlink /nix/var/nix/profiles/system)")
        local pinned=""
        if [ -e /nix/var/nix/gcroots/boot-stable ]; then
          local pinned_target
          pinned_target=$(readlink -f /nix/var/nix/gcroots/boot-stable)
          for link in /nix/var/nix/profiles/system-*-link; do
            if [ "$(readlink -f "$link")" = "$pinned_target" ]; then
              pinned=$(basename "$link")
              break
            fi
          done
        fi

        echo "NixOS system generations (newest 10 appear in the boot menu; hold Space at power-on to show it):"
        ls -d -v /nix/var/nix/profiles/system-*-link 2>/dev/null | while read -r link; do
          [ -e "$link" ] || continue
          local base
          base=$(basename "$link")
          local tag=""
          [ "$base" = "$active" ] && tag="$tag [ACTIVE]"
          [ "$base" = "$pinned" ] && tag="$tag [PINNED STABLE]"
          if [ -n "$tag" ]; then
            printf "  -> \033[1;32m%-22s%s\033[0m\n" "$base" "$tag"
          else
            printf "     %-22s\n" "$base"
          fi
        done
      }

      ff() {
        fastfetch
      }

      # af: cycle animated fastfetch logos from $ANIMATIONS_DIR (default ~/Pictures/animations).
      # Ctrl-C skips to the next clip; Ctrl-C twice within 1s quits.
      af() {
        local dir="''${ANIMATIONS_DIR:-$HOME/Pictures/animations}"
        local state="''${XDG_STATE_HOME:-$HOME/.local/state}/anifetch_index"
        local -a files=("$dir"/*.(gif|mp4|webm|mkv)(N))
        local n=''${#files}
        (( n )) || { echo "af: no gif/mp4/webm/mkv in $dir"; return 1; }
        local idx=0
        [[ -r "$state" ]] && idx=$(<"$state")
        [[ "$idx" == <-> ]] || idx=0

        # Measure the fastfetch info block once (it does not change between clips).
        local -a ff_lines=("''${(@f)$(fastfetch --logo none --pipe false 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')}")
        local nlines=''${#ff_lines} fw=0 l
        for l in "''${ff_lines[@]}"; do (( ''${#l} > fw )) && fw=''${#l}; done
        (( nlines < 1 )) && nlines=20
        (( fw < 1 )) && fw=60

        zmodload zsh/datetime
        local -F last_int=0
        local abort=0
        trap 'if (( EPOCHREALTIME - last_int < 1 )); then abort=1; else last_int=$EPOCHREALTIME; echo "ctrl-c: next one... (again to quit)"; fi' INT
        while (( ! abort )); do
          local file="''${files[$((idx % n + 1))]}"
          mkdir -p "''${state:h}" && print -r -- $((idx + 1)) >| "$state"
          echo "▶ ''${file:t}"

          local cols=''${COLUMNS:-80} rows=''${LINES:-24}
          local dims sw sh
          dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$file" 2>/dev/null)
          sw=''${dims%%x*} sh=''${dims##*x}
          [[ "$sw" == <1-> && "$sh" == <1-> ]] || { sw=16; sh=9; }

          # Logo area: left pad 4 + animation + gap 2 + fetch text <= cols.
          # Fit source aspect into wmax x (2*hmax) pixels (terminal cells are ~1:2).
          local wmax=$(( cols - 6 - fw )) hmax=$(( nlines < rows - 2 ? nlines : rows - 2 ))
          (( wmax < 1 )) && wmax=1
          (( hmax < 1 )) && hmax=1
          local W H
          if (( wmax * sh <= 2 * hmax * sw )); then
            W=$wmax; H=$(( W * sh / (2 * sw) ))
          else
            H=$hmax; W=$(( 2 * H * sw / sh ))
          fi
          anifetch "$file" -W $(( W > 0 ? W : 1 )) -H $(( H > 0 ? H : 1 ))
          idx=$((idx + 1))
        done
        trap - INT
        return 130
      }
    '';

  };


  programs.starship.enable = true;

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  xdg.configFile."starship.toml".source =
    ../../dotfiles/starship.toml;
}
