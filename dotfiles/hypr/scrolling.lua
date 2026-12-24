-- =============================================================================
-- scrolling.lua — native Hyprland scrolling layout (niri-style ribbon).
-- Uses built-in layout messages; one window.destroy hook clamps the view.
-- Preset widths (0.333/0.5/0.667/1.0) cycle like niri's Mod+R.
-- =============================================================================

local mainMod = "SUPER"

hl.config({
    scrolling = {
        column_width = 0.5,
        explicit_column_widths = "0.333, 0.5, 0.667, 1.0",
        fullscreen_on_one_column = true,
        focus_fit_method = 1,
        follow_focus = 1,
        direction = "right",
        wrap_focus = true,
        wrap_swapcol = true,
    },
    gestures = {
        workspace_swipe_forever = true,
        scrolling = {
            move_snap_to_grid = false,
            move_snap_cursor = false,
        },
    },
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "scroll_move" })

-- Special workspaces use dwindle; scrolling layout messages raise an error there.
-- An open special workspace is detected by visibility, so an empty one counts too.
local function special_open()
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.special and ws.visible then return true end
    end
    return false
end

local function on_scrolling_workspace()
    return hl.get_config("general:layout") == "scrolling" and not special_open()
end

-- Every scrolling bind goes through this: silent no-op off scrolling workspaces.
local function layout(msg)
    return function()
        if on_scrolling_workspace() then hl.dispatch(hl.dsp.layout(msg)) end
    end
end

-- Column width: next/previous preset, fine steps
hl.bind(mainMod .. " + SHIFT + Tab", function()
    if on_scrolling_workspace() then hl.dispatch(hl.dsp.exec_cmd(os.getenv("HOME") .. "/.config/hypr/scripts/cycle_column_width.sh")) end
end, { description = "cycle column width preset" })
local clamp_view
-- Dwindle keeps plain window resize; scrolling resizes the column.
local function resize_x(dx, msg)
    return function()
        if on_scrolling_workspace() then
            hl.dispatch(hl.dsp.layout(msg))
            clamp_view()
        else
            hl.dispatch(hl.dsp.window.resize({ x = dx, y = 0, relative = true }))
        end
    end
end
hl.bind(mainMod .. " + SHIFT + Right", resize_x(30, "colresize +0.05"), { repeating = true, description = "widen column or window" })
hl.bind(mainMod .. " + SHIFT + Left", resize_x(-30, "colresize -0.05"), { repeating = true, description = "narrow column or window" })
hl.bind(mainMod .. " + SHIFT + Up", hl.dsp.window.resize({ x = 0, y = -30, relative = true }), { repeating = true, description = "shrink window height" })
hl.bind(mainMod .. " + SHIFT + Down", hl.dsp.window.resize({ x = 0, y = 30, relative = true }), { repeating = true, description = "grow window height" })

hl.bind(mainMod .. " + SHIFT + mouse_down", resize_x(-30, "colresize -0.05"), { description = "shrink window or column with mouse wheel" })
hl.bind(mainMod .. " + SHIFT + mouse_up", resize_x(30, "colresize +0.05"), { description = "expand window or column with mouse wheel" })
hl.bind(mainMod .. " + X", hl.dsp.window.resize(), { mouse = true, description = "hold to resize window" })

-- Ribbon navigation and fitting
hl.bind(mainMod .. " + ALT + mouse_down", layout("move +col"), { description = "scroll ribbon right" })
hl.bind(mainMod .. " + ALT + mouse_up", layout("move -col"), { description = "scroll ribbon left" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "resize window with mouse" })

-- Niri-style view clamp: after a window closes, never leave empty space beside the columns.
-- Content that fits is left-aligned; wider content is pulled back so the ribbon ends on the screen edge.
-- window.destroy runs after the layout recalculated, so positions are final here.
-- Screen edges and column extent of the focused monitor's workspace. nil when there are no tiled windows.
-- `fit` layout messages resize columns in this Hyprland, so the view is only ever moved by pixels.
local function view_geometry()
    local mon = hl.get_monitors()
    local m
    for _, x in ipairs(mon) do if x.focused then m = x break end end
    m = m or mon[1]
    if not m then return nil end
    local ws = m.active_workspace
    local go, gi = hl.get_config("general:gaps_out"), hl.get_config("general:gaps_in")
    local edge = go.left + gi.left
    local g = {
        left = m.x + m.reserved.left + edge,
        right = m.x + m.width / m.scale - m.reserved.right - edge,
    }
    for _, w in ipairs(hl.get_windows()) do
        if w.mapped and not w.floating and w.workspace and w.workspace.id == ws.id then
            g.minx = math.min(g.minx or w.at.x, w.at.x)
            g.maxr = math.max(g.maxr or w.at.x + w.size.x, w.at.x + w.size.x)
        end
    end
    return g.minx and g or nil
end

local function move_view(delta)
    if math.abs(delta) > 3 then
        hl.dispatch(hl.dsp.layout("move " .. (delta > 0 and "+" or "") .. math.floor(delta)))
    end
end

-- Niri-style view clamp: after a window closes, moves, or a column is resized, never leave empty space beside the columns.
-- Content that fits is left-aligned; wider content is pulled back so the ribbon ends on the screen edge.
-- When a dwindle special workspace is open, defer clamping until it closes instead of sending scrolling messages to it.
local pending_clamp = false
function clamp_view()
    if hl.get_config("general:layout") ~= "scrolling" then return end
    if special_open() then
        pending_clamp = true
        return
    end
    pending_clamp = false
    local g = view_geometry()
    if not g then return end
    local slack = 3
    if g.maxr - g.minx <= g.right - g.left + slack or g.minx > g.left + slack then
        move_view(g.left - g.minx)
    elseif g.maxr < g.right - slack then
        move_view(g.right - g.maxr)
    end
end
hl.on("window.destroy", clamp_view)
hl.on("window.move_to_workspace", clamp_view)
hl.on("workspace.active", clamp_view)
hl.on("workspace.special_active", function()
    if not special_open() and pending_clamp then clamp_view() end
end)

local function bind_view(key, desc, delta_of)
    hl.bind(mainMod .. " + " .. key, function()
        if not on_scrolling_workspace() then return end
        local g = view_geometry()
        if g then move_view(delta_of(g)) end
    end, { description = desc })
end
bind_view("Home", "snap ribbon to beginning", function(g) return g.left - g.minx end)
bind_view("End", "snap ribbon to end", function(g) return g.right - g.maxr end)
bind_view("BackSpace", "bring active column into view", function(g)
    local w = hl.get_active_window()
    if not w then return 0 end
    if w.at.x < g.left then return g.left - w.at.x end
    if w.at.x + w.size.x > g.right then return g.right - (w.at.x + w.size.x) end
    return 0
end)
