-- Session environment for Hyprland-launched apps. Default applications come
-- from home-manager (lib/defaults.nix and desktop.settings -> sessionVariables); the literals below are
-- only fallbacks for a session started without them.
local function getenv_or(name, fallback)
    local v = os.getenv(name)
    if v == nil or v == "" then return fallback end
    return v
end

hl.env("PATH", (os.getenv("HOME") or "") .. "/.local/bin:" .. (os.getenv("PATH") or ""))
hl.env("NIXOS_OZONE_WL", "1")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_STYLE_OVERRIDE", "")

-- Default Applications
hl.env("TERMINAL", getenv_or("TERMINAL", "alacritty"))
hl.env("BROWSER", getenv_or("BROWSER", "chromium"))
hl.env("EDITOR", getenv_or("EDITOR", "gram"))
hl.env("FILEMANAGER", getenv_or("FILEMANAGER", "pcmanfm-qt"))

-- HiDPI toolkit scaling (2.0x integer display scale)
hl.env("GDK_SCALE", "2")
hl.env("QT_ENABLE_HIGHDPI_SCALING", "1")

-- Global Cursor Environment Variables
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "32")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("HYPRCURSOR_SIZE", "32")
