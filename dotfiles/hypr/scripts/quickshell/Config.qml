pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: config

    // =========================================================================
    // Core Paths & Environment
    // =========================================================================
    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string hyprDir: homeDir + "/.config/hypr"
    readonly property string qsScriptsDir: hyprDir + "/scripts/quickshell"
    readonly property string cacheDir: Caching.cacheDir

    readonly property string settingsJsonPath: hyprDir + "/settings.json"

    // Dynamic Hardware Sysfs Discovery (Multi-Hardware / Multi-Vendor Portability)
    property string backlightDevice: ""

    Process {
        id: hwDiscoveryProc
        running: true
        command: ["bash", "-c", "ls -d /sys/class/backlight/* 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text) return;
                let lines = this.text.trim().split("\n");
                if (lines[0] && lines[0].startsWith("/sys/class/backlight/")) {
                    config.backlightDevice = lines[0].trim();
                }
            }
        }
    }

    // State Tracking
    property bool dataReady: false
    property var rawSettings: ({})
    property var rawEnvs: ({})
    readonly property bool powerSaverActive: SysData.powerProfile === "power-saver"
    readonly property bool animationsEnabled: !powerSaverActive
    property bool topBarVisible: true
    property string topBarPosition: {
        try {
            let raw = "";
            if (typeof settingsFileWatcher.text === "function") raw = settingsFileWatcher.text();
            else if (typeof settingsFileWatcher.text === "string") raw = settingsFileWatcher.text;
            if (raw) {
                let cleaned = raw.replace(/\/\/[^\n]*/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
                let parsed = JSON.parse(cleaned);
                if (parsed.topbarPosition === "top" || parsed.topbarPosition === "left") {
                    return parsed.topbarPosition;
                }
            }
        } catch(e) {}
        return "left";
    }
    signal requestWidgetCommand(string cmd, string targetWidget, string arg)
    signal prepareForReload()

    function setTopBarPosition(pos) {
        if (pos !== "top" && pos !== "left") pos = "top";
        topBarPosition = pos;
        setSetting("topbarPosition", pos);
    }
    property bool isPopupOpen: false
    property string activeWidget: "hidden"
    property int gapsOut: 12
    property int barEdgeMargin: 5


    // =========================================================================
    // Generic Utilities
    // =========================================================================

    function sh(cmd) {
        Quickshell.execDetached(["bash", "-c", cmd]);
    }

    // --- JSON Operations ---
    function getSetting(key, fallbackValue) {
        return rawSettings.hasOwnProperty(key) ? rawSettings[key] : fallbackValue;
    }

    function setSetting(key, value) {
        rawSettings[key] = value;
        let tempObj = {};
        tempObj[key] = value;
        let safeJson = JSON.stringify(tempObj).replace(/'/g, "'\\''");

        // Two concurrent calls to setSetting()/updateJsonBulk() previously
        // raced: both would `cat` the file before either finished writing,
        // so whichever `mv` landed last silently discarded the other's
        // change (e.g. saveAllKeybinds() right after saveAppSettings() on
        // first boot). flock serializes the whole read-modify-write
        // section per settings file, so the second call now waits for the
        // first to fully finish (and therefore sees its result) instead
        // of racing it. `util-linux` (flock) is explicit in packages.nix.
        let cmd = `mkdir -p "$(dirname '${settingsJsonPath}')" '${cacheDir}' && ` +
                  `( flock -w 5 200 || exit 1; ` +
                  `[ ! -f '${settingsJsonPath}' ] && echo '{}' > '${settingsJsonPath}'; ` +
                  `echo '${safeJson}' | jq -s '.[0] * .[1]' '${settingsJsonPath}' - > '${settingsJsonPath}.tmp' && ` +
                  `mv '${settingsJsonPath}.tmp' '${settingsJsonPath}' ) 200>'${cacheDir}/settings.json.lock'`;
        sh(cmd);
    }

    function updateJsonBulk(dataObj) {
        let safeJson = JSON.stringify(dataObj).replace(/'/g, "'\\''");

        // See setSetting() above — same flock-guarded critical section,
        // same lock file, so the two stay mutually exclusive with each
        // other too (not just with themselves).
        let cmd = `mkdir -p "$(dirname '${settingsJsonPath}')" '${cacheDir}' && ` +
                  `( flock -w 5 200 || exit 1; ` +
                  `[ ! -f '${settingsJsonPath}' ] && echo '{}' > '${settingsJsonPath}'; ` +
                  `echo '${safeJson}' | jq -s '.[0] * .[1]' '${settingsJsonPath}' - > '${settingsJsonPath}.tmp' && ` +
                  `mv '${settingsJsonPath}.tmp' '${settingsJsonPath}' ) 200>'${cacheDir}/settings.json.lock'`;
        sh(cmd);

        for (let key in dataObj) rawSettings[key] = dataObj[key];
    }

    // --- Env Operations ---
    function getEnv(key, fallbackValue) {
        return rawEnvs.hasOwnProperty(key) ? rawEnvs[key] : fallbackValue;
    }

    function updateEnvBulk(filePath, envDict) {
        let cmds = [`mkdir -p "$(dirname '${filePath}')"`, `touch '${filePath}'`];
        for (let key in envDict) {
            rawEnvs[key] = envDict[key];
            let safeVal = envDict[key].toString().replace(/'/g, "'\\''");
            cmds.push(`if grep -q "^${key}=" '${filePath}'; then ` +
                      `sed -i "s|^${key}=.*|${key}='${safeVal}'|" '${filePath}'; ` +
                      `else echo "${key}='${safeVal}'" >> '${filePath}'; fi`);
        }
        // flock-guarded per-file, same reasoning as setSetting() above —
        // keyed on filePath so different .env files don't contend on the
        // same lock.
        sh(`( flock -w 5 200 || exit 1; ${cmds.join(" && ")} ) 200>'${filePath}.lock'`);
    }

    // =========================================================================
    // Legacy Specific Properties (Bound to Settings.qml)
    // =========================================================================
    property real uiScale: 1.0
    // =========================================================================
    // Centralized QuickShell Appearance & Theme Controls (Bound to settings.json)
    // =========================================================================
    // Options: themeMode = "dark" | "light"
    property string themeMode: config.getSetting("themeMode", "dark")
    // Popup & Card Appearance
    property string popupBackgroundSource: config.getSetting("popupBackgroundSource", "base")
    // Opacity options: 0.0 (transparent glass) to 1.0 (solid)
    property real popupOpacity: config.getSetting("popupOpacity", 0.14)
    property real cardOpacity: config.getSetting("cardOpacity", 0.04)
    property real topbarPillOpacity: config.getSetting("topbarPillOpacity", 0.35)
    property real topbarPillHoverOpacity: config.getSetting("topbarPillHoverOpacity", 0.60)
    // Border options: borderWidth = 0 (frameless) or 1 (hairline); borderOpacity = 0.04 - 0.30
    property int borderWidth: config.getSetting("borderWidth", 0)
    property real borderOpacity: config.getSetting("borderOpacity", 0.0)
    property real glassSpecular: config.getSetting("glassSpecular", 0.04)
    // Color source options: "surface1", "surface0", "base", "mantle", "crust", "glass", "primary", "mauve", "text"
    property string topbarColorSource: config.getSetting("topbarColorSource", "surface1")
    property string cardColorSource: config.getSetting("cardColorSource", "glass")
    property string clockColorSource: config.getSetting("clockColorSource", "text")
    property string textColorSource: config.getSetting("textColorSource", "text")
    property string accentColorSource: config.getSetting("accentColorSource", "primary")
    property string barAccentColorSource: config.getSetting("barAccentColorSource", "text")
    // CAVA gradient options: "soft" (monochrome intensity glow), "warm" (peach/mauve to primary), "ivory" (ivory to primary), "sapphire"
    property string cavaGradient: config.getSetting("cavaGradient", "soft")

    Theme { id: _theme }
    property bool isSolidMode: false
    property real effectivePopupOpacity: config.isSolidMode ? 1.0 : (_theme.isLightMode ? 0.30 : config.popupOpacity)

    property real effectiveCardOpacity: config.isSolidMode ? 1.0 : config.cardOpacity

    property real antiBleedOpacity: config.isSolidMode ? 0.0 : (_theme.isLightMode ? 0.18 : 0.04)

    // Dynamic border properties: in solid/wallpaper-killed black mode, enforce a 1px subtle hairline
    // matching the Wallust dark theme (surface1 @ 0.40 alpha) so widgets have clean edge definition
    // against pure-black OLED backgrounds without violating minimalism.
    readonly property int effectiveBorderWidth: config.isSolidMode ? 1 : config.borderWidth
    readonly property real effectiveBorderOpacity: config.isSolidMode ? 0.40 : config.borderOpacity
    readonly property color effectiveBorderColor: config.isSolidMode
        ? Qt.rgba(_theme.surface1.r, _theme.surface1.g, _theme.surface1.b, 0.40)
        : ((config.borderWidth > 0 && config.borderOpacity > 0)
            ? Qt.rgba(_theme.text.r, _theme.text.g, _theme.text.b, config.borderOpacity)
            : Qt.rgba(255, 255, 255, config.glassSpecular))

    // Single source of truth: toast notification pill matches effectivePopupOpacity
    property real toastOpacity: config.effectivePopupOpacity
    property bool topbarHelpIcon: true
    property int workspaceCount: 8
    property int initialWorkspaceCount: 8
    property string wallpaperDir: Quickshell.env("WALLPAPER_DIR") || (homeDir + "/Pictures/Wallpapers")
    property string language: ""
    property string kbOptions: Quickshell.env("HYPR_KEYBOARD_OPTIONS") || "grp:alt_shift_toggle"

    // Unified Master Window Size (to fix widget clipping/scaling mismatch)
    property real masterWidth: Screen.width
    property real masterHeight: Screen.height

    // =========================================================================
    // Boot Initialization (Runs once on start)
    // =========================================================================
    Component.onCompleted: {
        parseSettingsTextSync();
        parseAppearanceSync();
        config.updateSolidMode();
    }

    FileView {
        id: modesJsonWatcher
        path: Caching.modesJsonFile
        watchChanges: true
        onLoadedChanged: config.updateSolidMode()
        onTextChanged: config.updateSolidMode()
        onFileChanged: {
            modesJsonWatcher.reload();
            config.updateSolidMode();
        }
    }

    FileView {
        id: stateJsonWatcher
        path: Caching.stateJsonFile
        watchChanges: true
        onLoadedChanged: config.updateSolidMode()
        onTextChanged: config.updateSolidMode()
        onFileChanged: {
            stateJsonWatcher.reload();
            config.updateSolidMode();
        }
    }

    function updateSolidMode() {
        if (modesJsonWatcher.loaded) {
            let txt = (modesJsonWatcher.text() || "").trim();
            if (txt !== "") {
                try {
                    let parsed = JSON.parse(txt);
                    if (parsed && parsed.computed && typeof parsed.computed.opacity_solid === "boolean") {
                        config.isSolidMode = parsed.computed.opacity_solid;
                        return;
                    }
                } catch (e) {}
            }
        }
        if (stateJsonWatcher.loaded) {
            let stateText = (stateJsonWatcher.text() || "").trim();
            if (stateText !== "") {
                try {
                    let st = JSON.parse(stateText);
                    if (st) {
                        let modes = st.modes || {};
                        let pwr = st.power || {};
                        if (modes.wallpaperKilled === true || modes.gaming === true || pwr.profile === "power-saver") {
                            config.isSolidMode = true;
                            return;
                        }
                    }
                } catch (e) {}
            }
        }
        config.isSolidMode = false;
    }

    function applySettingsObject(cleanedSettings) {
        if (!cleanedSettings) return;
        config.rawSettings = cleanedSettings;

        if (config.rawSettings.uiScale !== undefined) config.uiScale = config.rawSettings.uiScale;
        if (config.rawSettings.themeMode !== undefined) config.themeMode = config.rawSettings.themeMode;
        if (config.rawSettings.popupBackgroundSource !== undefined) config.popupBackgroundSource = config.rawSettings.popupBackgroundSource;
        if (config.rawSettings.popupOpacity !== undefined) config.popupOpacity = config.rawSettings.popupOpacity;
        if (config.rawSettings.cardOpacity !== undefined) config.cardOpacity = config.rawSettings.cardOpacity;
        if (config.rawSettings.topbarPillOpacity !== undefined) config.topbarPillOpacity = config.rawSettings.topbarPillOpacity;
        if (config.rawSettings.topbarPillHoverOpacity !== undefined) config.topbarPillHoverOpacity = config.rawSettings.topbarPillHoverOpacity;
        if (config.rawSettings.borderWidth !== undefined) config.borderWidth = config.rawSettings.borderWidth;
        if (config.rawSettings.borderOpacity !== undefined) config.borderOpacity = config.rawSettings.borderOpacity;
        if (config.rawSettings.glassSpecular !== undefined) config.glassSpecular = config.rawSettings.glassSpecular;
        if (config.rawSettings.topbarColorSource !== undefined) config.topbarColorSource = config.rawSettings.topbarColorSource;
        if (config.rawSettings.topbarPosition !== undefined) config.topBarPosition = config.rawSettings.topbarPosition;
        if (config.rawSettings.cardColorSource !== undefined) config.cardColorSource = config.rawSettings.cardColorSource;
        if (config.rawSettings.clockColorSource !== undefined) config.clockColorSource = config.rawSettings.clockColorSource;
        if (config.rawSettings.textColorSource !== undefined) config.textColorSource = config.rawSettings.textColorSource;
        if (config.rawSettings.accentColorSource !== undefined) config.accentColorSource = config.rawSettings.accentColorSource;
        if (config.rawSettings.barAccentColorSource !== undefined) config.barAccentColorSource = config.rawSettings.barAccentColorSource;
        if (config.rawSettings.cavaGradient !== undefined) config.cavaGradient = config.rawSettings.cavaGradient;
        if (config.rawSettings.topbarHelpIcon !== undefined) config.topbarHelpIcon = config.rawSettings.topbarHelpIcon;
        if (config.rawSettings.wallpaperDir !== undefined) {
            let wp = config.rawSettings.wallpaperDir;
            if (wp.startsWith("~/")) wp = homeDir + wp.substring(1);
            config.wallpaperDir = wp;
        }
        if (config.rawSettings.language !== undefined && config.rawSettings.language !== "") config.language = config.rawSettings.language;
        if (config.rawSettings.kbOptions !== undefined) config.kbOptions = config.rawSettings.kbOptions;
        if (config.rawSettings.workspaceCount !== undefined) {
            config.workspaceCount = config.rawSettings.workspaceCount;
            config.initialWorkspaceCount = config.rawSettings.workspaceCount;
        }
        config.dataReady = true;
    }

    function parseSettingsTextSync() {
        try {
            let raw = "";
            if (typeof settingsFileWatcher.text === "function") {
                raw = settingsFileWatcher.text();
            } else if (typeof settingsFileWatcher.text === "string") {
                raw = settingsFileWatcher.text;
            }
            raw = raw ? raw.trim() : "";
            if (!raw || raw.length === 0) return;
            let cleaned = raw.replace(/\/\/[^\n]*/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
            if (cleaned && cleaned.length > 0 && cleaned !== "{}") {
                let parsed = JSON.parse(cleaned);
                applySettingsObject(parsed);
            }
        } catch (e) {
            // Ignore parse errors on transient writes
        }
    }


    function parseAppearanceSync() {
        try {
            let txt = "";
            if (typeof appearanceFileWatcher.text === "function") txt = appearanceFileWatcher.text();
            else if (typeof appearanceFileWatcher.text === "string") txt = appearanceFileWatcher.text;
            if (txt) {
                let match = txt.match(/gaps_out\s*=\s*(\d+)/);
                if (match && match[1]) {
                    let parsed = parseInt(match[1]);
                    if (!isNaN(parsed) && parsed >= 0) {
                        config.gapsOut = parsed;
                    }
                }
            }
        } catch (e) {}
    }

    FileView {
        id: appearanceFileWatcher
        path: config.hyprDir + "/appearance.lua"
        watchChanges: true
        blockLoading: true
        onLoadedChanged: config.parseAppearanceSync()
        onFileChanged: {
            appearanceFileWatcher.reload();
            config.parseAppearanceSync();
        }
        onTextChanged: config.parseAppearanceSync()
    }

    FileView {
        id: settingsFileWatcher
        path: config.settingsJsonPath
        watchChanges: true
        blockLoading: true
        onLoadedChanged: config.parseSettingsTextSync()
        onFileChanged: {
            settingsFileWatcher.reload();
            config.parseSettingsTextSync();
        }
        onTextChanged: config.parseSettingsTextSync()
    }
}
