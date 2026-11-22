-- https://wiki.hypr.land/Configuring/Variables/#misc
hl.config({
    misc = {
        force_default_wallpaper = 0, -- Disable mascot wallpaper, render background_color
        disable_hyprland_logo   = true,
        background_color        = 0x000000, -- OLED pure pitch-black (0 light emitted on OLED)
        key_press_enables_dpms  = false,    -- Disallow keypresses from waking DPMS to prevent typing keys into focused windows/lockscreen
        mouse_move_enables_dpms = true,     -- Wakes display cleanly on mouse/touchpad movement
        splash_font_family      = "JetBrainsMono Nerd Font",
    },

    -- https://wiki.hypr.land/Configuring/Variables/#debug
    debug = {
        vfr              = true, -- POWER OPTIMIZATION: Only render when the screen changes
        damage_tracking  = 2, -- FULL DAMAGE TRACKING: Render only damaged rectangles to prevent 120Hz 2.8K frame drops
    },

    -- Layout
    dwindle = {
        preserve_split = true,
    },

    -- Binds
    binds = {
        scroll_event_delay = 0,
    },

    -- Cursor: Prevents inconsistent cursor focus warping and keeps mouse centered in magnified viewport
    cursor = {
        no_warps = true,
        zoom_rigid = true,
        zoom_detached_camera = false,
    },
})