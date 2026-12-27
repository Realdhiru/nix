local home = os.getenv("HOME") or ""
local desktop_state = os.getenv("DESKTOP_STATE_DIR") or ((os.getenv("XDG_STATE_HOME") or (home .. "/.local/state")) .. "/desktop")

local function opacity_mode()
    local f = io.open(desktop_state .. "/modes/modes.json", "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content and #content > 0 then
            local solid = content:match('"opacity_solid"%s*:%s*true') ~= nil
            local wp_kill = content:match('"wallpaper%-kill"%s*:%s*true') ~= nil
            local saver = content:match('"power%-saver"%s*:%s*true') ~= nil
            return solid, (wp_kill and not saver)
        end
    end
    return false, false
end

local function is_special_ws(ws)
    if not ws then return false end
    return (ws.special == true) or (tostring(ws.name or ""):sub(1, 8) == "special:")
end

local function apply_window_opacity(w)
    if not w or not w.address then return end
    local solid, skip_sp = opacity_mode()
    local prop_val = (solid and not (skip_sp and is_special_ws(w.workspace))) and "1" or "unset"
    hl.dispatch(hl.dsp.window.set_prop({ window = "address:" .. w.address, prop = "opaque", value = prop_val }))
end

-- Opacity options: "0.0" (transparent) to "1.0" (opaque). Glass range: "0.50" to "0.70"
hl.window_rule({ match = { class = "^app.liten.Gram$" }, opacity = "0.76" })
hl.window_rule({ match = { class = "^(health-check-probe)$" }, workspace = "special:silent silent", opacity = "0.0 override 0.0 override" })
hl.window_rule({ match = { class = "^(Alacritty)$", title = "^(health-check-probe)$" }, workspace = "special:silent silent", opacity = "0.0 override 0.0 override" })
hl.window_rule({ match = { class = "^(Alacritty)$" }, opacity = "0.70" })
hl.window_rule({ match = { class = "^(pcmanfm-qt)$" }, opacity = "0.6" })

-- Special workspaces use Dwindle layout instead of Scrolling
hl.workspace_rule({ workspace = "special:magic", layout = "dwindle" })
hl.workspace_rule({ workspace = "special:music", layout = "dwindle" })
hl.workspace_rule({ workspace = "special:silent", layout = "dwindle" })

-- Dynamic solid mode enforcement (wallpaper-kill keeps special:* windows transparent)
do
    local solid = opacity_mode()
    if solid then
        for _, w in ipairs(hl.get_windows()) do
            apply_window_opacity(w)
        end
    end
end

hl.on("window.open", function(w)
    apply_window_opacity(w)
end)

hl.on("window.move_to_workspace", function(w)
    apply_window_opacity(w)
end)

-- ======================================================
-- Spotify Lyrics Popup (CEF / chromium-browser)
-- ======================================================
hl.window_rule({
    match = { class = "^(chromium-browser)$", title = ".*•.*" },
    float = true,
    pin = true,
    size = { 300, 95 },
    opacity = "1.0 override 1.0 override",
    no_shadow = true,
})

-- ======================================================
-- Global Rules
-- ======================================================

-- Ignore app maximize requests so tiling layout stays intact; allow normal fullscreen.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })

-- Automatically center all modal dialogs ("Are you sure?", file prompts, confirmation boxes)
hl.window_rule({ match = { modal = true }, float = true, center = true })

-- Automatically center all floating XWayland popups/dialogs
hl.window_rule({ match = { xwayland = true, float = true }, center = true })

-- Prevent focus issues with transient XWayland windows
hl.window_rule({ match = { class = "^$", title = "^$", xwayland = true, float = true }, no_focus = true })

-- ======================================================
-- Bluetooth Manager
-- ======================================================

hl.window_rule({ match = { class = "^(blueman-manager)$" }, float = true, center = true, size = { 700, 500 } })

-- ======================================================
-- KDE Connect
-- ======================================================

hl.window_rule({ match = { class = "^(org\\.kde\\.kdeconnect\\.app|kdeconnect-app)$" }, float = true, center = true, size = { 750, 550 } })

-- ======================================================
-- PipeWire Volume Control
-- ======================================================

hl.window_rule({ match = { class = "^(com\\.saivert\\.pwvucontrol)$" }, float = true, center = true, size = { 900, 600 } })

-- ======================================================
-- PCManFM Search Files (dialog only, main window unaffected)
-- ======================================================

hl.window_rule({ match = { class = "^(pcmanfm-qt)$", title = "^(Search Files)$" }, float = true, center = true })


-- ======================================================
-- Picture-in-Picture
-- ======================================================

-- Universal Picture-in-Picture (matches any browser/app PiP title)
hl.window_rule({
    match = { title = "^(.*[Pp]icture[- ][Ii]n[- ][Pp]icture.*)$" },
    float = true,
    pin = true,
    size = { "25%", "25%" },
    move = { "73%", "72%" },
    opacity = "1.0 override 1.0 override",
})

-- ======================================================
-- System Dialogs, Portals & Authentication
-- ======================================================

hl.window_rule({ match = { class = "^(polkit-gnome-authentication-agent-1)$" }, float = true, center = true, pin = true })
hl.window_rule({ match = { class = "^(nm-connection-editor)$" }, float = true, center = true, size = { 700, 500 } })
hl.window_rule({ match = { class = "^(xdg-desktop-portal-gtk|org\\.freedesktop\\.impl\\.portal\\.desktop\\.kde)$" }, float = true, center = true, pin = true, size = { 900, 600 } })
hl.window_rule({ match = { class = "^(org\\.kde\\.kcalc|gnome-calculator)$" }, float = true, center = true })
hl.window_rule({ match = { class = "^(filelight)$" }, float = true, center = true, size = { 950, 650 } })
hl.window_rule({ match = { class = "^(lxqt-archiver)$" }, float = true, center = true, size = { 850, 550 } })
hl.window_rule({ match = { class = "^(hyprland-share-picker)$" }, float = true, center = true, pin = true, size = { 650, 400 } })
hl.window_rule({ match = { title = "^(Select what to share.*)$" }, float = true, center = true, pin = true, size = { 650, 400 } })
hl.window_rule({ match = { title = "^(Choose what to share.*|Share your screen.*|Screen Sharing.*)$" }, float = true, center = true, pin = true, size = { 650, 400 } })

-- ======================================================
-- Image Viewers (Popup modal for photo openers)
-- ======================================================

hl.window_rule({ match = { class = "^(org\\.gnome\\.Loupe)$" }, float = true, center = true, size = { 850, 550 } })


-- ======================================================
-- Idle Inhibit & Video Rules (Fullscreen Video / Games / YouTube)
-- ======================================================

hl.window_rule({ match = { class = "^(mpv)$" }, idle_inhibit = "focus" })

-- ======================================================
-- Nested X server
-- Opens fullscreen using the active output's current mode and scale.
-- ======================================================

hl.window_rule({
    match = { class = "^Xephyr$" },
    fullscreen = true,
})

-- ======================================================
-- Quickshell
-- ======================================================

hl.window_rule({ match = { title = "^app-launcher$" }, float = true, center = true, size = { 1200, 600 } })

-- ======================================================
-- Layer Rules
-- ======================================================

-- Fuzzel (Native Wayland launcher) - matched to Quickshell liquid glass
hl.layer_rule({ match = { namespace = "^(fuzzel|launcher)$" }, blur = true })
hl.layer_rule({ match = { namespace = "^(fuzzel|launcher)$" }, ignore_alpha = 0.05 })
hl.layer_rule({ match = { namespace = "^(fuzzel|launcher)$" }, animation = "fade" })

-- Quickshell (Liquid Glassmorphism on bar, sidebar, popups, drawer, and toast)
hl.layer_rule({ match = { namespace = "^(quickshell|qs-.*)$" }, blur = true })
hl.layer_rule({ match = { namespace = "^(quickshell|qs-.*)$" }, ignore_alpha = 0.05 })
hl.layer_rule({ match = { namespace = "^(quickshell|qs-.*)$" }, animation = "none" })

-- Wallpaper Daemons (Instant, Zero Animation Jump)
hl.layer_rule({ match = { namespace = "^(awww-daemon|mpvpaper)$" }, animation = "none" })
