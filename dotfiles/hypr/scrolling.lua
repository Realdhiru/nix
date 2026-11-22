-- =============================================================================
-- scrolling.lua — Single Unified Engine for Continuous Scrolling Layout
-- Niri-style space-filling ribbon, zero-centering, and Dwindle resize parity.
-- Works uniformly across standard workspaces and special workspaces.
-- =============================================================================

local mainMod = "SUPER"
local is_syncing = false
local user_resized_windows = {}
local auto_expanded_windows = {}

-- 1. Compositor Layout & Gesture Configuration
hl.config({
    scrolling = {
        column_width = 0.5,
        focus_fit_method = 1,              -- 1 = Minimal scroll to edge; never forcibly centers focused column
        follow_focus = 0,                  -- 0 = Ribbon stays steady; does not scroll or jump on click or hover focus
        fullscreen_on_one_column = true,  -- Single window fills 100% monitor width
        direction = "right",
        wrap_focus = true,
        wrap_swapcol = true,
        explicit_column_widths = "0.333, 0.5, 0.667, 1.0",
    },
    gestures = {
        workspace_swipe_forever = true,
        scrolling = {
            move_snap_to_grid = false,     -- Free kinetic scrolling; stops where gesture ends without forced column snap
            move_snap_cursor = false,
        },
    },
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "scroll_move" })

-- 2. Geometry & Workspace Helpers
local function get_left_margin()
    local home = os.getenv("HOME") or ""
    local f = io.open(home .. "/.config/hypr/settings.json", "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content and content:match('"topbarPosition"%s*:%s*"top"') then
            return 12
        end
    end
    -- Default is "left" topbar position (36px bar + 16px padding/gap = 52px)
    return 52
end

local function get_monitor_width()
    local mons = hl.get_monitors()
    for _, m in ipairs(mons) do
        if m.focused then
            local scale = tonumber(m.scale) or 1.0
            if scale <= 0 then scale = 1.0 end
            local w = tonumber(m.width) or 2880
            return math.floor(w / scale)
        end
    end
    if #mons > 0 then
        local m = mons[1]
        local scale = tonumber(m.scale) or 1.0
        if scale <= 0 then scale = 1.0 end
        local w = tonumber(m.width) or 2880
        return math.floor(w / scale)
    end
    return 1440
end

local function is_special_workspace(target)
    if not target then return false end
    if type(target) == "string" and (target:find("^special:") or target:find("special")) then
        return true
    end
    if type(target) == "number" and target < 0 then
        return true
    end
    return false
end

local function get_current_workspace()
    local win = hl.get_active_window()
    if win and win.workspace then
        if win.workspace.name and win.workspace.name:find("^special:") then
            return win.workspace.name
        end
        if win.workspace.id and win.workspace.id ~= 0 then
            return win.workspace.id
        end
    end
    local ws = hl.get_active_workspace()
    return ws and (ws.id or ws.name)
end

local function match_workspace(w, ws_target)
    if not w or not w.workspace or not ws_target then return false end
    if type(ws_target) == "number" then
        return w.workspace.id == ws_target or w.workspace.name == tostring(ws_target)
    else
        return w.workspace.name == ws_target or tostring(w.workspace.id) == tostring(ws_target)
    end
end

local function get_tiled_windows_on_workspace(ws_target, exclude_addr)
    local list = {}
    local target = ws_target or get_current_workspace()
    if not target then return list end
    for _, w in ipairs(hl.get_windows()) do
        if w.mapped and not w.floating and match_workspace(w, target) then
            if not exclude_addr or w.address ~= exclude_addr then
                local w_w = (w.size and w.size.x) or 0
                local w_h = (w.size and w.size.y) or 0
                if w_w > 50 and w_h > 50 then
                    table.insert(list, w)
                end
            end
        end
    end
    table.sort(list, function(a, b)
        return ((a.at and a.at.x) or 0) < ((b.at and b.at.x) or 0)
    end)
    return list
end

local function is_any_window_fullscreen(ws_target)
    local target = ws_target or get_current_workspace()
    if not target then return false end
    for _, w in ipairs(hl.get_windows()) do
        if match_workspace(w, target) and w.fullscreen and w.fullscreen ~= 0 then
            return true
        end
    end
    return false
end

local function is_active_context_scrolling()
    -- 1. Check if any special workspace is currently active/visible on the focused monitor
    local mons = hl.get_monitors()
    for _, m in ipairs(mons) do
        if m.focused then
            if m.specialWorkspace and m.specialWorkspace.name and m.specialWorkspace.name ~= "" then
                return false
            end
            local cur_ws = m.activeWorkspace
            if cur_ws and (is_special_workspace(cur_ws.name) or is_special_workspace(cur_ws.id)) then
                return false
            end
            if cur_ws and cur_ws.tiled_layout and cur_ws.tiled_layout ~= "" and cur_ws.tiled_layout ~= "scrolling" then
                return false
            end
            break
        end
    end

    -- 2. Check active window's workspace
    local active_win = hl.get_active_window()
    if active_win and active_win.workspace then
        if is_special_workspace(active_win.workspace.name) or is_special_workspace(active_win.workspace.id) then
            return false
        end
    end

    -- 3. Check general layout
    local gen = hl.get_config("general:layout")
    if gen ~= "scrolling" then
        return false
    end

    return true
end

local function is_scrolling_layout(ws_target)
    -- 1. If general layout is not scrolling, standard workspaces run dwindle
    local gen = hl.get_config("general:layout")
    if gen ~= "scrolling" then
        return false
    end

    -- 2. If active window belongs to a special workspace, Hyprland delegates layout to dwindle
    local active_win = hl.get_active_window()
    if active_win and active_win.workspace and active_win.workspace.name and active_win.workspace.name:find("^special:") then
        return false
    end

    local target = ws_target or get_current_workspace()
    if not target or is_special_workspace(target) then
        return false
    end

    -- 3. Check for workspace-specific layout override if present
    if type(target) == "number" then
        local ws = hl.get_workspace(target)
        if ws and ws.tiled_layout and ws.tiled_layout ~= "" and ws.tiled_layout ~= "scrolling" then
            return false
        end
    end
    for _, w in ipairs(hl.get_workspaces()) do
        if (type(target) == "number" and w.id == target) or (type(target) == "string" and w.name == target) then
            if w.tiled_layout and w.tiled_layout ~= "" and w.tiled_layout ~= "scrolling" then
                return false
            end
        end
    end
    return true
end

-- 3. Space-Filling Scaling & Boundary Normalization
-- Ensures 1 window fills the usable monitor width, and multiple windows default to half usable width,
-- strictly respecting manual user resizes (via mouse drag or tandem resize shortcuts).
local function sync_workspace_layout(ws_target, exclude_addr)
    if is_syncing then return end
    if not is_active_context_scrolling() then return end

    local cur_ws = get_current_workspace()
    if not cur_ws or is_special_workspace(cur_ws) then return end
    if ws_target and not match_workspace({ workspace = { id = cur_ws, name = tostring(cur_ws) } }, ws_target) then
        return
    end

    local target_ws = cur_ws
    if not is_scrolling_layout(target_ws) or is_any_window_fullscreen(target_ws) then return end

    local wins = get_tiled_windows_on_workspace(target_ws, exclude_addr)
    local count = #wins
    if count == 0 then return end

    local left_margin = get_left_margin()
    local first = wins[1]
    local cur_x = (first.at and first.at.x)

    is_syncing = true
    pcall(function()
        local active_win = hl.get_active_window()
        local active_ws = active_win and active_win.workspace and (active_win.workspace.id or active_win.workspace.name)

        if count == 1 then
            -- 1 window: spans 100% full usable screen natively via fullscreen_on_one_column = true
            -- Never call colresize 1.0! Doing so locks the column width to 1.0 permanently,
            -- preventing Hyprland from automatically reducing it to half when a 2nd window opens.
            if cur_x and cur_x ~= left_margin then
                hl.dispatch(hl.dsp.layout("fit tobeg"))
            end
        elseif count == 2 then
            -- 2 windows: Dwindle-like reciprocal split parity.
            -- If user resized one window via mouse drag or tandem resize, balance the other window
            -- so both windows cleanly partition 100% usable width without off-screen drift.
            local prev_active = active_win and active_win.address
            local w1 = wins[1]
            local w2 = wins[2]
            local usable_w = get_monitor_width() - left_margin - 12 - 10

            local w1_resized = user_resized_windows[w1.address]
            local w2_resized = user_resized_windows[w2.address]

            if w1_resized and not w2_resized then
                local w1_w = (w1.size and w1.size.x) or 0
                if w1_w > 100 and usable_w > 200 then
                    local frac1 = math.max(0.2, math.min(0.8, w1_w / usable_w))
                    local frac2 = 1.0 - frac1
                    hl.dispatch(hl.dsp.focus({ window = "address:" .. w2.address }))
                    hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", frac2)))
                    user_resized_windows[w2.address] = true
                end
            elseif w2_resized and not w1_resized then
                local w2_w = (w2.size and w2.size.x) or 0
                if w2_w > 100 and usable_w > 200 then
                    local frac2 = math.max(0.2, math.min(0.8, w2_w / usable_w))
                    local frac1 = 1.0 - frac2
                    hl.dispatch(hl.dsp.focus({ window = "address:" .. w1.address }))
                    hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", frac1)))
                    user_resized_windows[w1.address] = true
                end
            elseif not w1_resized and not w2_resized then
                -- Neither manually resized: default to 50/50 side-by-side
                for _, w in ipairs(wins) do
                    local w_w = (w.size and w.size.x) or 0
                    if auto_expanded_windows[w.address] or w_w > 750 then
                        hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address }))
                        hl.dispatch(hl.dsp.layout("colresize default"))
                        auto_expanded_windows[w.address] = nil
                    end
                end
            end

            if prev_active then
                hl.dispatch(hl.dsp.focus({ window = "address:" .. prev_active }))
            end

            -- Strict boundary lock: ribbon must start flush with left_margin
            hl.dispatch(hl.dsp.layout("fit tobeg"))
        elseif count >= 3 then
            -- Multiple windows: default to half (0.5) usable screen space
            local prev_active = active_win and active_win.address
            for _, w in ipairs(wins) do
                if not user_resized_windows[w.address] then
                    local w_w = (w.size and w.size.x) or 0
                    if auto_expanded_windows[w.address] or w_w > 750 then
                        hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address }))
                        hl.dispatch(hl.dsp.layout("colresize default"))
                        auto_expanded_windows[w.address] = nil
                    end
                end
            end
            if prev_active then
                hl.dispatch(hl.dsp.focus({ window = "address:" .. prev_active }))
            end

            -- Ensure ribbon never leaves an empty gap on the left
            local updated_wins = get_tiled_windows_on_workspace(target_ws)
            if #updated_wins > 0 and updated_wins[1].at and updated_wins[1].at.x then
                local u_x = updated_wins[1].at.x
                if u_x > left_margin then
                    hl.dispatch(hl.dsp.layout("fit tobeg"))
                end
            end
        end
    end)
    is_syncing = false
end

-- 4. Dynamic Resizing (Keyboard & Mouse Wheel — Niri Independent Column Scaling & Tandem Pairing)
local function smart_resize(dx, dy)
    local ws_target = get_current_workspace()
    if not ws_target or is_any_window_fullscreen(ws_target) or (dy ~= 0 and dx == 0) then
        hl.dispatch(hl.dsp.window.resize({ x = dx, y = dy, relative = true }))
        return
    end

    local active_win = hl.get_active_window()
    if not active_win or active_win.floating or (active_win.fullscreen and active_win.fullscreen ~= 0) then
        hl.dispatch(hl.dsp.window.resize({ x = dx, y = dy, relative = true }))
        return
    end

    if not is_scrolling_layout(ws_target) or not is_active_context_scrolling() then
        hl.dispatch(hl.dsp.window.resize({ x = dx, y = dy, relative = true }))
        return
    end

    if active_win.address then
        user_resized_windows[active_win.address] = true
    end

    local wins = get_tiled_windows_on_workspace(ws_target)
    if #wins == 2 then
        local w1 = wins[1]
        local w2 = wins[2]
        local delta_frac = (dx > 0) and 0.03 or -0.03

        local is_w1 = (active_win.address == w1.address)
        local target = is_w1 and w1 or w2
        local other = is_w1 and w2 or w1
        user_resized_windows[target.address] = true
        user_resized_windows[other.address] = true

        pcall(function()
            hl.dispatch(hl.dsp.layout(string.format("colresize %+0.02f", delta_frac)))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. other.address }))
            hl.dispatch(hl.dsp.layout(string.format("colresize %+0.02f", -delta_frac)))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. target.address }))
            hl.dispatch(hl.dsp.layout("fit tobeg"))
        end)
    else
        local delta_frac = (dx > 0) and 0.05 or -0.05
        pcall(function()
            hl.dispatch(hl.dsp.layout(string.format("colresize %+0.02f", delta_frac)))
            local cur_wins = get_tiled_windows_on_workspace(ws_target)
            if #cur_wins > 0 and cur_wins[1].at and cur_wins[1].at.x > get_left_margin() then
                hl.dispatch(hl.dsp.layout("fit tobeg"))
            end
        end)
    end
end

-- 5. Bounded Ribbon Navigation (Mouse Wheel)
local function scroll_ribbon_left()
    if not is_active_context_scrolling() then return end
    local ws_target = get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local wins = get_tiled_windows_on_workspace(ws_target)
    if #wins <= 1 then return end

    local first_x = (wins[1].at and wins[1].at.x) or 0
    local left_margin = get_left_margin()

    -- Strict left boundary: leftmost window must NEVER exceed left_margin into void
    if first_x >= left_margin then
        if first_x > left_margin then
            pcall(function() hl.dispatch(hl.dsp.layout("fit tobeg")) end)
        end
        return
    end

    -- Ensure Hyprland has a focused tiled window on this workspace so layoutmsg knows which tape to scroll
    local cur_win = hl.get_active_window()
    if not cur_win or cur_win.floating or not match_workspace(cur_win, ws_target) then
        hl.dispatch(hl.dsp.focus({ window = "address:" .. wins[1].address }))
    end

    hl.dispatch(hl.dsp.layout("move -col"))
    pcall(function()
        local post_wins = get_tiled_windows_on_workspace(ws_target)
        if #post_wins > 0 and post_wins[1].at and post_wins[1].at.x >= left_margin then
            hl.dispatch(hl.dsp.layout("fit tobeg"))
        end
    end)
end

local function scroll_ribbon_right()
    if not is_active_context_scrolling() then return end
    local ws_target = get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local wins = get_tiled_windows_on_workspace(ws_target)
    if #wins <= 1 then return end

    local first_x = (wins[1].at and wins[1].at.x) or 0
    local last = wins[#wins]
    local last_right = ((last.at and last.at.x) or 0) + ((last.size and last.size.x) or 0)
    local left_margin = get_left_margin()
    local right_margin = get_monitor_width() - 12

    if first_x >= left_margin and last_right <= right_margin then
        if first_x > left_margin then
            pcall(function() hl.dispatch(hl.dsp.layout("fit tobeg")) end)
        end
        return
    end

    if last_right <= right_margin then
        return
    end

    -- Ensure Hyprland has a focused tiled window on this workspace so layoutmsg knows which tape to scroll
    local cur_win = hl.get_active_window()
    if not cur_win or cur_win.floating or not match_workspace(cur_win, ws_target) then
        hl.dispatch(hl.dsp.focus({ window = "address:" .. wins[#wins].address }))
    end

    hl.dispatch(hl.dsp.layout("move +col"))
end

-- 6. Keybindings Registration
-- Keyboard tandem resize
hl.bind(mainMod .. " + SHIFT + Right", function() smart_resize(30, 0) end, { repeating = true, description = "resize window right" })
hl.bind(mainMod .. " + SHIFT + Left", function() smart_resize(-30, 0) end, { repeating = true, description = "resize window left" })
hl.bind(mainMod .. " + SHIFT + Up", function() smart_resize(0, -30) end, { repeating = true, description = "resize window up" })
hl.bind(mainMod .. " + SHIFT + Down", function() smart_resize(0, 30) end, { repeating = true, description = "resize window down" })

-- Mouse wheel tandem resize
hl.bind(mainMod .. " + SHIFT + mouse_down", function() smart_resize(-30, 0) end, { description = "shrink window with mouse wheel" })
hl.bind(mainMod .. " + SHIFT + mouse_up", function() smart_resize(30, 0) end, { description = "expand window with mouse wheel" })

-- Mouse drag window resize & move release normalization
hl.bind(mainMod .. " + X", hl.dsp.window.resize(), { mouse = true, description = "hold to resize window" })
hl.bind(mainMod .. " + X", function()
    local win = hl.get_active_window()
    if win and win.address then user_resized_windows[win.address] = true end
    sync_workspace_layout()
end, { release = true, description = "normalize layout on resize release" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "resize window with mouse" })
hl.bind(mainMod .. " + mouse:273", function()
    local win = hl.get_active_window()
    if win and win.address then user_resized_windows[win.address] = true end
    sync_workspace_layout()
end, { release = true, description = "normalize layout on resize release" })
hl.bind(mainMod .. " + mouse:272", function()
    sync_workspace_layout()
end, { release = true, description = "normalize layout on mouse move release" })

-- Mouse wheel ribbon scrolling
hl.bind(mainMod .. " + ALT + mouse_down", scroll_ribbon_right, { description = "scroll ribbon right with mouse wheel" })
hl.bind(mainMod .. " + ALT + mouse_up", scroll_ribbon_left, { description = "scroll ribbon left with mouse wheel" })

-- Emergency snap & Ribbon View Alignment
hl.bind(mainMod .. " + Home", function() hl.dispatch(hl.dsp.layout("fit tobeg")) end, { description = "snap ribbon to beginning" })
hl.bind(mainMod .. " + End", function() hl.dispatch(hl.dsp.layout("fit toend")) end, { description = "snap ribbon to end" })
hl.bind(mainMod .. " + BackSpace", function() hl.dispatch(hl.dsp.layout("fit active")) end, { description = "fit active window on screen" })

-- 7. Workspace Normalization Lifecycle Events
hl.on("window.active", function(w)
    if not is_active_context_scrolling() then return end
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name)) or get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local wins = get_tiled_windows_on_workspace(ws_target)
    if #wins > 0 and wins[1].at and wins[1].at.x then
        local first_x = wins[1].at.x
        local left_margin = get_left_margin()
        -- Only normalize ribbon origin if there are at most 2 windows (which must fit on screen),
        -- or if the ribbon drifted into the void (> left_margin) when multiple windows exist.
        -- NEVER reset tape offset when first_x < left_margin with 3+ windows, because off-screen
        -- translation is the foundational mechanic of ribbon navigation!
        if (#wins <= 2 and first_x ~= left_margin) or (#wins > 2 and first_x > left_margin) then
            pcall(function() hl.dispatch(hl.dsp.layout("fit tobeg")) end)
        end
    end
end)
hl.on("window.open", function(w)
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name))
    sync_workspace_layout(ws_target)
end)

hl.on("window.close", function(w)
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name))
    local addr = (w and w.address)
    if addr then
        user_resized_windows[addr] = nil
        auto_expanded_windows[addr] = nil
    end
    sync_workspace_layout(ws_target, addr)
end)

hl.on("window.destroy", function()
    sync_workspace_layout()
end)

-- Initial state sync on load (guarded to prevent no-monitor layout dispatch on cold boot)
if #hl.get_monitors() > 0 then
    pcall(sync_workspace_layout)
end
