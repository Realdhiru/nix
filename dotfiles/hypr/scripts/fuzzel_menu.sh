#!/usr/bin/env bash
#
# fuzzel_menu.sh -- Unified Fuzzel runner for Applications & File Search
# Consolidates application launcher and spotlight file finder with adaptive
# opacity and compact 2x HiDPI scaling matching QuickShell.
#
set -euo pipefail

MODE="${1:-app}"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
MODE_FILE="$RUNTIME_DIR/fuzzel_mode"
CONTROL_LOCK="$RUNTIME_DIR/fuzzel_mode.lock"
mkdir -p "$RUNTIME_DIR"
exec 9>"$CONTROL_LOCK"
flock -x 9

# Colours and opacities come from theme.json (wallust/theme.sh decides them); nothing is decided here.
THEME_JSON="$HOME/.cache/theme/theme.json"
COLOR_ARGS=()
if [ -r "$THEME_JSON" ]; then
    tok() { jq -r --arg k "$1" '.[$k] // empty' "$THEME_JSON" | tr -d '#'; }
    alpha() { awk -v a="$(jq -r --arg k "$1" '.surfaces[$k]' "$THEME_JSON")" 'BEGIN { printf "%02x", a * 255 }'; }
    panel_a=$(alpha panel)
    is_solid=$(jq -r '.solid // false' "$THEME_JSON")
    if [ "$is_solid" = "true" ]; then
        panel_a=ff
        sel_a=ff
        sel_col=$(tok surface2)
        border_col="$(tok surface1)66"
    else
        sel_col=$(tok surface1)
        border_col="$(tok surface2)00"
        if [ "$(jq -r '.mode' "$THEME_JSON")" = "glass" ]; then sel_a=80; else sel_a=ff; fi
    fi
    COLOR_ARGS=(
        "--background-color=$(tok base)$panel_a"
        "--border-color=$border_col"
        "--text-color=$(tok text)ff"
        "--input-color=$(tok text)ff"
        "--prompt-color=$(tok subtext0)ff"
        "--placeholder-color=$(tok overlay0)ff"
        "--selection-color=${sel_col}${sel_a}"
        "--selection-text-color=$(tok text)ff"
        "--match-color=$(tok accent)ff"
        "--selection-match-color=$(tok accent)ff"
    )
fi

# If fuzzel is already open: toggle off if same mode, or switch seamlessly if different mode
if pgrep -x fuzzel >/dev/null 2>&1; then
    ACTIVE_MODE="$(cat "$MODE_FILE" 2>/dev/null || echo "")"
    if [ "$ACTIVE_MODE" = "$MODE" ]; then
        pkill -x fuzzel || { flock -u 9; exit 1; }
        rm -f "$MODE_FILE"
        flock -u 9
        exit 0
    fi
    pkill -x fuzzel || { flock -u 9; exit 1; }
fi

printf '%s\n' "$MODE" > "$MODE_FILE"
flock -u 9



case "$MODE" in
    app|apps)
        EXTRA_ARGS=()
        exec fuzzel "${COLOR_ARGS[@]}" "${EXTRA_ARGS[@]}"
        ;;

    file|files)
        FUZZEL_ARGS=(
            --dmenu
            --match-mode=fzf
            --hide-before-typing
            --anchor=center
            --width=48
            --lines=6
            --line-height=22
            --font="JetBrainsMono Nerd Font:size=9.5"
            --icon-theme=buuf-nestort
            --horizontal-pad=14
            --vertical-pad=10
            --inner-pad=6
            --border-radius=12
            --layer=overlay
            --keyboard-focus=exclusive
            --with-nth=1
            --match-nth='{3..}'
            --accept-nth=2
            --nth-delimiter=$'\t'
            --prompt="  "
            --placeholder="Search files, folders, or /pdf /img /code..."
        )


        file_list=$(mktemp "${TMPDIR:-/tmp}/fuzzel-files.XXXXXX")
        trap 'rm -f "$file_list" "$file_list.errors"' EXIT
        COMMON_EXCLUDES=(
            --exclude .git
            --exclude node_modules
            --exclude .cache
            --exclude .cargo
            --exclude .rustup
            --exclude .local
            --exclude .mozilla
            --exclude .direnv
            --exclude .gemini
            --exclude .var
            --exclude .steam
            --exclude .wine
            --exclude .npm
            --exclude .vscode-oss
            --exclude .vscode-oss-shared
            --exclude .android
            --exclude .aws
            --exclude .bun
            --exclude .terraform.d
            --exclude target
            --exclude dist
            --exclude build
            --exclude '*/Session Storage'
            --exclude '*/Local Storage'
            --exclude '*/IndexedDB'
            --exclude '*/Service Worker'
            --exclude '*/Partitions'
            --exclude '*/Crash Reports'
            --exclude '*/Crashpad'
            --exclude '*/GPUCache'
            --exclude '*/Code Cache'
            --exclude '*/blob_storage'
        )
        CONFIG_EXCLUDES=(
            --exclude BraveSoftware
            --exclude chromium
            --exclude chromium-headless
            --exclude google-chrome
            --exclude zen
            --exclude neo-browser
            --exclude net.imput.helium
            --exclude VSCodium
            --exclude Code
            --exclude Antigravity
            --exclude Codex
            --exclude CodeTantra-SEA
            --exclude obsidian
            --exclude thunderbird
            --exclude heroic
        )
        if ! {
            fd --max-depth 6 "${COMMON_EXCLUDES[@]}" --exclude Games --type f --type d . "$HOME"
            fd --max-depth 4 "${COMMON_EXCLUDES[@]}" "${CONFIG_EXCLUDES[@]}" --type f --type d . "$HOME/.config"
        } 2>"$file_list.errors" | \
            awk -v home="$HOME" '{
                raw = $0;
                is_dir = (raw ~ /\/$/);
                sub(/\/$/, "", raw);
                full = raw;
                sub(home "/?", "~/", full);
                n = split(full, parts, "/");
                fname = parts[n];
                dir = "";
                for (i = 1; i < n; i++) {
                    dir = (i == 1 ? parts[i] : dir "/" parts[i]);
                }
                ext = "";
                if (!is_dir && match(fname, /\.[a-zA-Z0-9]+$/)) {
                    ext = tolower(substr(fname, RSTART + 1));
                }
                glyph = is_dir ? "󰉋" : "󰈔";
                tags = is_dir ? "/dir /folder" : "/file";
                if (is_dir) {
                    # keep folder glyph and tags
                } else if (ext ~ /^(png|jpg|jpeg|webp|gif|svg|bmp|ico|tiff|avif|raw)$/) {
                    glyph = "󰋩";
                    tags = "/image /images /img /photo /pic";
                } else if (ext ~ /^(mp4|mkv|avi|mov|webm|flv|wmv|m4v|mpg|mpeg)$/) {
                    glyph = "󰕧";
                    tags = "/video /videos /vid /movie";
                } else if (ext ~ /^(mp3|flac|wav|ogg|m4a|opus|aac|wma|mid|midi)$/) {
                    glyph = "󰎈";
                    tags = "/audio /music /song /sound";
                } else if (ext ~ /^(pdf|djvu|epub)$/) {
                    glyph = "󰈦";
                    tags = "/doc /docs /document /pdf";
                } else if (ext ~ /^(doc|docx|odt|txt|rtf|md|org)$/) {
                    glyph = "󰈙";
                    tags = "/doc /docs /document /text";
                } else if (ext ~ /^(csv|xls|xlsx|ods)$/) {
                    glyph = "󰈛";
                    tags = "/doc /docs /document /sheet";
                } else if (ext ~ /^(ppt|pptx|odp)$/) {
                    glyph = "󰈧";
                    tags = "/doc /docs /document /slides";
                } else if (ext ~ /^(zip|tar|gz|bz2|xz|7z|rar|zst|tgz)$/) {
                    glyph = "󰛫";
                    tags = "/archive /zip /tar";
                } else if (ext ~ /^(json|yaml|yml|toml|conf|ini|desktop)$/) {
                    glyph = "󰒓";
                    tags = "/code /conf /config";
                } else if (ext ~ /^(nix|lua|sh|bash|zsh|fish|py|js|ts|jsx|tsx|rs|go|c|cpp|h|hpp)$/) {
                    glyph = "󰅩";
                    tags = "/code /dev /script";
                }
                if (ext != "") {
                    tags = tags " /" ext;
                }
                printf "%s %-28s  %s\t%s\t%s\t%s\t%s\n", glyph, fname, dir, raw, fname, dir, tags;
            }' > "$file_list"; then
            cat "$file_list.errors" >&2
            rm -f "$file_list.errors"
            exit 1
        fi
        rm -f "$file_list.errors"
        SELECTED_FILE=""
        FUZZEL_STATUS=0
        SELECTED_FILE=$(fuzzel "${COLOR_ARGS[@]}" "${FUZZEL_ARGS[@]}" < "$file_list" 2>/dev/null) || FUZZEL_STATUS=$?
        [[ "$FUZZEL_STATUS" -eq 0 || "$FUZZEL_STATUS" -eq 1 ]] || exit "$FUZZEL_STATUS"

        if [ -n "$SELECTED_FILE" ] && [ -e "$SELECTED_FILE" ]; then
            DIR_PATH="$SELECTED_FILE"
            [ -f "$SELECTED_FILE" ] && DIR_PATH=$(dirname "$SELECTED_FILE")
            pcmanfm-qt "$DIR_PATH" >/dev/null 2>&1 &
        fi
        ;;

    emoji|emojis|glyph|glyphs)
        SUBMODE="emoji"
        [ "$MODE" = "glyph" ] || [ "$MODE" = "glyphs" ] && SUBMODE="glyph"

        EMOJI_DB="$HOME/.config/hypr/assets/emoji.db"
        [ -f "$EMOJI_DB" ] || EMOJI_DB="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/assets/emoji.db"

        GLYPH_DB="$HOME/.config/hypr/assets/glyph.db"
        [ -f "$GLYPH_DB" ] || GLYPH_DB="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/assets/glyph.db"

        QUERY=""
        while true; do
            if [ "$SUBMODE" = "emoji" ]; then
                DB_PATH="$EMOJI_DB"
                FONT="JetBrainsMono Nerd Font,Noto Color Emoji:size=11"
                PROMPT="󰞅 "
                PLACEHOLDER="Search emojis...  [Tab: Glyphs]"
            else
                DB_PATH="$GLYPH_DB"
                FONT="JetBrainsMono Nerd Font,Noto Color Emoji:size=11"
                PROMPT="󰄛 "
                PLACEHOLDER="Search nerd glyphs...  [Tab: Emojis]"
            fi

            if [ ! -f "$DB_PATH" ]; then
                notify-send -a "Fuzzel" -u low "DB Missing"
                exit 1
            fi

            FUZZEL_ARGS=(
                --dmenu
                --match-mode=exact
                --anchor=center
                --width=46
                --lines=8
                --line-height=26
                --font="$FONT"
                --horizontal-pad=16
                --vertical-pad=10
                --inner-pad=6
                --border-radius=12
                --layer=overlay
                --keyboard-focus=exclusive
                --with-nth=1
                --match-nth=3
                --accept-nth=2
                --nth-delimiter=$'\t'
                --prompt="$PROMPT"
                --placeholder="$PLACEHOLDER"
                --override="key-bindings.execute-or-next=none"
                --override="key-bindings.custom-1=Tab"
            )

            [ -n "$QUERY" ] && FUZZEL_ARGS+=(--search="$QUERY")


            SELECTION=""
            EXIT_CODE=0
            SELECTION=$(fuzzel "${COLOR_ARGS[@]}" "${FUZZEL_ARGS[@]}" < "$DB_PATH" 2>/dev/null) || EXIT_CODE=$?

            if [ "$EXIT_CODE" -eq 10 ]; then
                # Tab pressed: toggle mode with a clean, empty search box
                QUERY=""
                if [ "$SUBMODE" = "emoji" ]; then
                    SUBMODE="glyph"
                else
                    SUBMODE="emoji"
                fi
                continue
            elif [ "$EXIT_CODE" -eq 0 ] && [ -n "$SELECTION" ]; then
                printf "%s" "$SELECTION" | wl-copy --type text/plain\;charset=utf-8
                notify-send -a "Clipboard" -u low "Copied $SELECTION"
                break
            else
                # User pressed Escape or cancelled
                break
            fi
        done
        ;;

    keybinds|keys)
        # Rows are "display<TAB>combo<TAB>search text". Data is the live `hyprctl binds -j`.
        ROWS=$(hyprctl binds -j | jq -r '
          def keyname: . as $k | ({
            "XF86AudioRaiseVolume":"Volume up","XF86AudioLowerVolume":"Volume down","XF86AudioMute":"Mute",
            "XF86AudioMicMute":"Mic mute","XF86MonBrightnessUp":"Brightness up","XF86MonBrightnessDown":"Brightness down",
            "XF86AudioPlay":"Play","XF86AudioPause":"Pause","XF86AudioNext":"Next track","XF86AudioPrev":"Previous track",
            "XF86AudioStop":"Stop","XF86KbdBrightnessUp":"Keyboard light up","XF86KbdBrightnessDown":"Keyboard light down",
            "XF86Display":"Display","XF86PowerOff":"Power","SPACE":"Space","PERIOD":"Period","slash":"/","Print":"Print Screen",
            "escape":"Esc","Escape":"Esc","mouse:272":"Left click","mouse:273":"Right click","mouse_up":"Wheel up",
            "mouse_down":"Wheel down","switch:on:Lid Switch":"Lid close","switch:off:Lid Switch":"Lid open"
          }[$k] // (if ($k | length) == 1 then ($k | ascii_upcase) else $k end));
          def combo: [ (if (.modmask % 128) >= 64 then "Super" else empty end),
                       (if (.modmask % 8) >= 4 then "Ctrl" else empty end),
                       (if (.modmask % 16) >= 8 then "Alt" else empty end),
                       (if (.modmask % 2) >= 1 then "Shift" else empty end),
                       (if (.key | test("^(Alt|Control|Super|Shift)_[LR]$")) then empty else (.key | keyname) end) ] | join(" + ");
          def sections: ["Launch","Windows","Workspaces","Widgets","Media & volume","Display & power","Screenshots & recording","Wallpaper & theme","Modes","Mouse & gestures","Other"];
          def section($d):
            if   ($d|test("mouse|zoom|wheel|gesture";"i")) then "Mouse & gestures"
            elif ($d|test("screenshot|capture|ocr|record";"i")) then "Screenshots & recording"
            elif ($d|test("widget|quickshell|topbar|keybinds|\\bbar\\b|sunset|kde connect|tray";"i")) then "Widgets"
            elif ($d|test("wallpaper|theme";"i")) then "Wallpaper & theme"
            elif ($d|test("\\bmode\\b|gaming|saver|lock all keybinds|unlock keybinds";"i")) then "Modes"
            elif ($d|test("volume|media|play|pause|track|mute|microphone|stop|brightness|backlight";"i")) then "Media & volume"
            elif ($d|test("display|monitor|power|suspend|lock|lid|rotate|sleep|inhibit";"i")) then "Display & power"
            elif ($d|test("workspace|magic|special|empty";"i")) then "Workspaces"
            elif ($d|test("window|focus|move|pin|float|tiling|fullscreen|resize|drag|close|direction|pseudo|layout|column|ribbon";"i")) then "Windows"
            elif ($d|test("launch|launcher|finder|picker|emoji|terminal|browser|editor|file|\\bapp\\b|bluetooth|audio control";"i")) then "Launch"
            else "Other" end;
          # Extra words a person might type. Matching is exact, so meaning must be added here.
          def key_aliases: [
            ["Super","win windows meta mod logo"], ["Ctrl","control ctl"], ["Alt","option"],
            ["Print Screen","prtsc prtscr printscreen"], ["Esc","escape"], ["Delete","del"],
            ["Up|Down|Left$|Right$","arrow arrows"], ["Left click","lmb mouse1 click"], ["Right click","rmb mouse2 click"],
            ["Wheel","scroll mousewheel"], ["/","slash"], ["Period","dot"], ["Space","spacebar"]
          ];
          def desc_aliases: [
            ["close","quit exit kill"], ["fullscreen","full screen maximize"], ["screenshot|capture","snip snapshot grab"],
            ["volume","sound audio louder quieter"], ["mute","silence"], ["brightness","backlight dim"],
            ["terminal","console shell cli"], ["browser","web internet"], ["file manager","files explorer folder"],
            ["wallpaper","background"], ["theme","dark light colour color appearance"], ["workspace","desktop virtual"],
            ["lock","secure"], ["suspend|sleep","standby"], ["launcher","run menu apps applications"],
            ["clipboard","copy paste history"], ["network","wifi internet connection"], ["bluetooth","bt"],
            ["float","floating"], ["move","drag"], ["focus","switch"]
          ];
          def aliases($c; $d): ([ key_aliases[] | select(. as $a | $c | test($a[0])) | .[1] ]
                              + [ desc_aliases[] | select(. as $a | $d | test($a[0]; "i")) | .[1] ]) | join(" ");
          [ .[] | { d: (.description // ""), c: combo, sm: (.submap // ""), mk: ([.modmask, .key, .submap] | tostring) } ] as $b
          | ($b | group_by(.mk) | map({ (.[0].mk): (map(.d) | unique | length) }) | add) as $conf
          | $b | unique_by([.c, .d])
          | group_by([.d, .sm])
          | map({ d: .[0].d, sm: .[0].sm, mk: .[0].mk, c1: .[0].c, c: (map(.c) | join(" / ")), cc: (map(.c | ascii_downcase | gsub(" "; "")) | join(" ")) })
          | map(. + { sec: section(.d) })
          | map(. + { si: (. as $r | sections | index($r.sec)) })
          | sort_by([.si, .c])
          | (map(.c | length) | max) as $w
          | .[]
          | [ (.c + (" " * ($w - (.c | length))) + "  " + .d
               + (if .sm != "" then "  [" + .sm + "]" else "" end)
               + (if $conf[.mk] > 1 then "  [conflict]" else "" end)),
              .c1,
              (.d + " " + .c + " " + .cc + " " + aliases(.c; .d)) ]
          | @tsv') || ROWS=""
        [ -n "$ROWS" ] || { notify-send -a "Keybinds" -u low "No binds"; exit 1; }

        FUZZEL_ARGS=(
            --dmenu
            --match-mode=exact
            --anchor=center
            --width=76
            --lines=14
            --line-height=22
            --font="JetBrainsMono Nerd Font:size=9.5"
            --horizontal-pad=16
            --vertical-pad=10
            --inner-pad=6
            --border-radius=12
            --layer=overlay
            --keyboard-focus=exclusive
            --with-nth=1
            --match-nth=3
            --accept-nth=2
            --nth-delimiter=$'\t'
            --prompt="󰌌 "
            --placeholder="Search keybinds..."
        )
        SELECTION=""
        EXIT_CODE=0
        SELECTION=$(printf '%s\n' "$ROWS" | fuzzel "${COLOR_ARGS[@]}" "${FUZZEL_ARGS[@]}" 2>/dev/null) || EXIT_CODE=$?
        if [ "$EXIT_CODE" -eq 0 ] && [ -n "$SELECTION" ]; then
            printf '%s' "$SELECTION" | wl-copy --type text/plain\;charset=utf-8
            notify-send -a "Keybinds" -u low "Copied $SELECTION"
        fi
        ;;

    *)
        echo "Usage: $0 {app|file|emoji|glyph|keybinds}"
        exit 1
        ;;
esac
