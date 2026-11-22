local home = os.getenv("HOME") or ""
local desktop_state = os.getenv("DESKTOP_STATE_DIR") or ((os.getenv("XDG_STATE_HOME") or (home .. "/.local/state")) .. "/desktop")
local layout_file = desktop_state .. "/layout/current_layout.txt"

local current_layout = "dwindle"
local lf = io.open(layout_file, "r")
if lf then
    local val = lf:read("*l")
    lf:close()
    if val and (val == "scrolling" or val == "dwindle") then
        current_layout = val
    end
end

local blur_enabled = true
local shadow_enabled = true
local anim_enabled = true
local allow_tearing = false
local direct_scanout = 0

local modes_file = desktop_state .. "/modes/modes.json"
local mf = io.open(modes_file, "r")
if mf then
    local content = mf:read("*a")
    mf:close()
    if content then
        if content:match('"blur"%s*:%s*false') then blur_enabled = false end
        if content:match('"shadow"%s*:%s*false') then shadow_enabled = false end
        if content:match('"animations"%s*:%s*false') then anim_enabled = false end
        if content:match('"tearing"%s*:%s*1') then allow_tearing = true end
        local ds = content:match('"direct_scanout"%s*:%s*([0-9]+)')
        if ds then direct_scanout = tonumber(ds) end
    end
end

hl.config({
    general = {
        gaps_in  = 5,
        gaps_out = 12,

        border_size = 0,

        col = {
            active_border   = { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 },
            inactive_border = "rgba(595959aa)",
        },

        -- Set to true enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = true,

        allow_tearing = allow_tearing,

        layout = current_layout,
    },

    render = {
        direct_scanout = direct_scanout,
        cm_auto_hdr = 0,
        send_content_type = false,
    },

    decoration = {
        rounding       = 12,
        rounding_power = 3,

        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = shadow_enabled,
            range        = 4,
            render_power = 3,
            color        = "rgba(1a1a1a44)",
        },

        blur = {
            enabled  = blur_enabled,
            size     = 8,
            passes   = 1,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = anim_enabled,
    },
})