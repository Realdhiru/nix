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
                hl.dispatch(hl.dsp.layout("move " .. tostring(left_margin - cur_x)))
            end
        elseif count >= 2 then
            -- Multiple windows: default to half (0.5) usable screen space
            -- If any window was previously pinned to 1.0 (or is wider than 750px without manual user resize),
            -- reset its column width back to default (0.5) so both windows share the screen side-by-side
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

            -- Ensure ribbon is flush with left_margin (accounting for left sidebar vs topbar)
            local updated_wins = get_tiled_windows_on_workspace(target_ws)
            if #updated_wins > 0 and updated_wins[1].at and updated_wins[1].at.x then
                local u_x = updated_wins[1].at.x
                if u_x ~= left_margin then
                    hl.dispatch(hl.dsp.layout("move " .. tostring(left_margin - u_x)))
                end
            end
        end
    end)
    is_syncing = false
end

-- 4. Dynamic Resizing (Keyboard & Mouse Wheel — Niri Independent Column Scaling)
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

    -- Record that user has manually resized this window so automatic sizing respects it
    if active_win.address then
        user_resized_windows[active_win.address] = true
    end

    local delta_frac = (dx > 0) and 0.05 or -0.05
    pcall(function()
        hl.dispatch(hl.dsp.layout(string.format("colresize %+0.02f", delta_frac)))
    end)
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
            pcall(function() hl.dispatch(hl.dsp.layout("move " .. tostring(left_margin - first_x))) end)
        end
        return
    end

    hl.dispatch(hl.dsp.layout("move -col"))
    pcall(function()
        local post_wins = get_tiled_windows_on_workspace(ws_target)
        if #post_wins > 0 and post_wins[1].at and post_wins[1].at.x > left_margin then
            hl.dispatch(hl.dsp.layout("move " .. tostring(left_margin - post_wins[1].at.x)))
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
    local right_margin = 1440 - 12

    if first_x >= left_margin and last_right <= right_margin then
        if first_x > left_margin then
            pcall(function() hl.dispatch(hl.dsp.layout("move " .. tostring(left_margin - first_x))) end)
        end
        return
    end

    if last_right <= right_margin then
        if last_right < right_margin and #wins > 1 then
            pcall(function() hl.dispatch(hl.dsp.layout("move " .. tostring(right_margin - last_right))) end)
        end
        return
    end

    hl.dispatch(hl.dsp.layout("move +col"))
    pcall(function()
        local post_wins = get_tiled_windows_on_workspace(ws_target)
        if #post_wins > 0 then
            local u_last = post_wins[#post_wins]
            local u_right = ((u_last.at and u_last.at.x) or 0) + ((u_last.size and u_last.size.x) or 0)
            if u_right < right_margin and #post_wins > 1 then
                hl.dispatch(hl.dsp.layout("move " .. tostring(right_margin - u_right)))
            end
        end
    end)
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

-- Mouse drag window resize & release normalization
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

-- Mouse wheel ribbon scrolling
hl.bind(mainMod .. " + ALT + mouse_down", scroll_ribbon_right, { description = "scroll ribbon right with mouse wheel" })
hl.bind(mainMod .. " + ALT + mouse_up", scroll_ribbon_left, { description = "scroll ribbon left with mouse wheel" })

-- 7. Workspace Normalization Lifecycle Events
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
