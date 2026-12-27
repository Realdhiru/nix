#!/usr/bin/env bash
# Fast wallpaper indexer - native awk/bash generator (replaces heavy python/sklearn)
SRC_DIR="${1:-${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}}"
OUTPUT_FILE="${2:-$HOME/.cache/quickshell/wallpaper_index.json}"
CACHE_DIR="${QS_CACHE_WALLPAPER_PICKER:-$HOME/.cache/quickshell/wallpaper_picker}"
COLOR_DIR="$CACHE_DIR/colors_markers"
FLAT_DIR="$CACHE_DIR/flat"

mkdir -p "$CACHE_DIR" "$(dirname "$OUTPUT_FILE")"
exec 8>"${CACHE_DIR}/indexer.lock"
flock -w 30 8 || exit 0

# Shared hex -> band/key/theme scorer (same file ingest.sh uses)
THEME_AWK="${WALLPAPER_BACKEND_DIR:-$HOME/.config/wallpaper/backend}/colortheme.awk"
AWK_HEX2SCORE="$(cat "$THEME_AWK")"

if [ -d "$FLAT_DIR" ] && [ -d "$COLOR_DIR" ]; then
    gawk -v src="$SRC_DIR" -v color_dir="$COLOR_DIR" -v flat_dir="$FLAT_DIR" "$AWK_HEX2SCORE"'
    BEGIN {
        ls_cmd = "ls \"" color_dir "\" 2>/dev/null";
        while ((ls_cmd | getline m) > 0) {
            h = substr(m, 1, 32);
            hex = tolower(substr(m, length(m)-5));
            cat = "Dark";
            n = split(m, parts, "_");
            for (i=1; i<=n; i++) {
                if (parts[i] == "CAT") {
                    cat = toupper(substr(parts[i+1],1,1)) tolower(substr(parts[i+1],2));
                    break;
                }
            }
            marker_hex[h] = hex;
            marker_cat[h] = cat;
        }
        close(ls_cmd);

        now = systime();
        printf "{\"srcDir\":\"%s\",\"updatedAt\":%d,\"items\":[\n", src, now;
        cmd = "find \"" flat_dir "\" -type l -printf \"%f\\t%l\\n\" 2>/dev/null";
        count = 0;
        while ((cmd | getline l) > 0) {
            split(l, f_target, "\t");
            fn_sym = f_target[1];
            real_path = f_target[2];
            h = substr(fn_sym, 1, 32);
            fn = substr(fn_sym, 34);
            if (fn == "") continue;
            hex = marker_hex[h];
            if (hex == "") hex = "1e1e2e";
            is_vid = (tolower(fn) ~ /\.(mp4|mkv|mov|webm)$/) ? "true" : "false";

            hex2score(hex, sc);
            cat = sc["cat"];
            if (is_vid == "true") cat = "Videos";
            else if (tolower(fn) ~ /\.gif$/) cat = "Gifs";
            # GIFs and videos have no Light/Dark split: hue wheel first, then greys
            if (cat == "Videos" || cat == "Gifs") sc["rank"] = (sc["band"] == 1) ? 1 : 2;

            # Canonical sort order matching WallpaperPicker.qml:
            # Videos first (0), GIFs second (1), static images third (2)
            fn_low = tolower(fn);
            type_rank = 2;
            if (fn_low ~ /\.(mp4|mkv|mov|webm)$/) type_rank = 0;
            else if (fn_low ~ /\.gif$/) type_rank = 1;

            # Band 1 (chromatic) before Band 0 (achromatic)
            inv_band = (sc["band"] == 1 ? 0 : 1);
            s_key = sprintf("%d_%d_%08.2f_%s", type_rank, inv_band, sc["key"], fn_low);

            json_str = sprintf("{\"fileName\":\"%s\",\"cleanName\":\"%s\",\"filePath\":\"%s\",\"hex\":\"#%s\",\"band\":%d,\"colorKey\":%.2f,\"themeRank\":%d,\"shade\":%.2f,\"bucket\":\"%s\",\"theme\":\"%s\",\"isVideo\":%s}", fn_sym, fn, real_path, hex, sc["band"], sc["key"], sc["rank"], sc["shade"], cat, tolower(cat), is_vid);

            count++;
            sort_keys[count] = s_key;
            items_by_key[s_key] = json_str;
        }
        close(cmd);

        asort(sort_keys);
        for (i = 1; i <= count; i++) {
            k = sort_keys[i];
            if (i > 1) printf ",\n";
            printf "%s", items_by_key[k];
        }
        print "\n]}";
    }
    ' > "${OUTPUT_FILE}.tmp" && mv -f "${OUTPUT_FILE}.tmp" "$OUTPUT_FILE"

elif [ -d "$COLOR_DIR" ]; then
    ls "$COLOR_DIR" 2>/dev/null | gawk -F'_' -v src="$SRC_DIR" "$AWK_HEX2SCORE"'
    BEGIN {
        print "{\"srcDir\":\"" src "\",\"updatedAt\":" systime() ",\"items\":[" ;
        first=1;
    }
    {
        hash=$1;
        hex=tolower($NF);
        cat="Dark";
        for(i=2; i<=NF; i++) {
            if ($i == "CAT") {
                cat=toupper(substr($(i+1),1,1)) substr(tolower($(i+1)),2);
                break;
            }
        }
        fname = substr($0, length(hash)+2);
        sub(/_CAT_.*/, "", fname);
        sub(/_HEX_.*/, "", fname);
        if (fname == "") next;

        hex2score(hex, sc);
        cat = sc["cat"];
        if (tolower(fname) ~ /\.(mp4|mkv|mov|webm)$/) cat = "Videos";
        else if (tolower(fname) ~ /\.gif$/) cat = "Gifs";
        if (cat == "Videos" || cat == "Gifs") sc["rank"] = (sc["band"] == 1) ? 1 : 2;

        if (!first) printf ",\n";
        first=0;
        printf "{\"fileName\":\"%s\",\"filePath\":\"%s/%s\",\"hex\":\"#%s\",\"band\":%d,\"colorKey\":%.2f,\"themeRank\":%d,\"shade\":%.2f,\"bucket\":\"%s\",\"theme\":\"%s\"}", fname, src, fname, hex, sc["band"], sc["key"], sc["rank"], sc["shade"], cat, tolower(cat);
    }
    END {
        print "\n]}"
    }' > "${OUTPUT_FILE}.tmp" && mv -f "${OUTPUT_FILE}.tmp" "$OUTPUT_FILE"
fi

PATHS_FILE="${OUTPUT_FILE%/*}/wallpaper_paths.txt"
if [ -f "$OUTPUT_FILE" ]; then
    jq '
      def clean_name:
        if startswith("000_") then .[4:]
        elif (length > 33 and .[32:33] == "_") then .[33:]
        else . end;
      def type_rank:
        ((.cleanName // (.fileName | clean_name)) | ascii_downcase) as $fn |
        if (.isVideo == true or ($fn | test("\\.(mp4|mkv|mov|webm)$"))) then 0
        elif ($fn | endswith(".gif")) then 1
        else 2 end;

      .items |= sort_by(
          type_rank,
          (.themeRank // 99),
          (.shade // 0),
          ((.cleanName // (.fileName | clean_name)) | ascii_downcase)
        )
    ' "$OUTPUT_FILE" > "${OUTPUT_FILE}.tmp" 2>/dev/null && mv -f "${OUTPUT_FILE}.tmp" "$OUTPUT_FILE" 2>/dev/null || true

    jq -r '.items[].filePath' "$OUTPUT_FILE" > "${PATHS_FILE}.tmp" 2>/dev/null && mv -f "${PATHS_FILE}.tmp" "$PATHS_FILE" 2>/dev/null || true
fi
