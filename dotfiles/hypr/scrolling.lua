-- =============================================================================
-- scrolling.lua — native Hyprland scrolling layout (niri-style ribbon).
-- Uses only built-in layout messages; no move/resize correction hooks.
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

local function layout(msg)
    return hl.dsp.layout(msg)
end

-- Special workspaces use dwindle; scrolling layout messages would raise an error there.
local function on_scrolling_workspace()
    if hl.get_config("general:layout") ~= "scrolling" then return false end
    for _, w in ipairs(hl.get_windows()) do
        if w.active then return not (w.workspace and w.workspace.special) end
    end
    return true
end

local function scrolling_only(msg)
    return function()
        if on_scrolling_workspace() then hl.dispatch(layout(msg)) end
    end
end

-- Column width: next/previous preset, fine steps
hl.bind(mainMod .. " + SHIFT + Tab", scrolling_only("colresize +conf"), { description = "cycle column width preset" })
-- Dwindle keeps plain window resize; scrolling resizes the column.
local function resize_x(dx, msg)
    return function()
        if on_scrolling_workspace() then
            hl.dispatch(layout(msg))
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
hl.bind(mainMod .. " + Home", layout("fit tobeg"), { description = "snap ribbon to beginning" })
hl.bind(mainMod .. " + End", layout("fit toend"), { description = "snap ribbon to end" })
hl.bind(mainMod .. " + BackSpace", layout("fit active"), { description = "fit active column into view" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "resize window with mouse" })
