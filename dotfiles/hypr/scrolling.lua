-- =============================================================================
-- scrolling.lua — Single Unified Engine for Continuous Scrolling Layout
-- Niri-style space-filling ribbon, zero-centering, and Dwindle resize parity.
-- Works uniformly across standard workspaces and special workspaces.
-- =============================================================================

local mainMod = "SUPER"
local is_syncing = false
local user_resized_workspace = {}
local user_resized_cols = {}

-- 1. Compositor Layout & Gesture Configuration
hl.config({
    scrolling = {
        column_width = 0.5,
        focus_fit_method = 1,              -- 1 = Minimal scroll to edge; brings focused column into view
        follow_focus = 1,                  -- 1 = Ribbon follows focus smoothly on click or key navigation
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
local cached_left_margin = nil
local cached_margin_time = 0
local function get_left_margin()
    local now = os.time()
    if cached_left_margin ~= nil and (now - cached_margin_time) < 2 then
        return cached_left_margin
    end
    cached_margin_time = now
    local home = os.getenv("HOME") or ""
    local f = io.open(home .. "/.config/hypr/settings.json", "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content and content:match('"topbarPosition"%s*:%s*"top"') then
            cached_left_margin = 12
            return 12
        end
    end
    -- Default is "left" topbar position: 45px sidebar + 12px outer gap = 57px
    cached_left_margin = 57
    return 57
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

local function get_columns_on_workspace(ws_target, exclude_addr)
    local wins = get_tiled_windows_on_workspace(ws_target, exclude_addr)
    local cols = {}
    for _, w in ipairs(wins) do
        local x = (w.at and w.at.x) or 0
        local found = false
        for _, col in ipairs(cols) do
            if math.abs(col.x - x) <= 15 then
                table.insert(col.windows, w)
                found = true
                break
            end
        end
        if not found then
            table.insert(cols, {
                x = x,
                width = (w.size and w.size.x) or 0,
                windows = { w },
            })
        end
    end
    table.sort(cols, function(a, b) return a.x < b.x end)
    return cols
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
    -- 1. Fast path: check general layout FIRST without expensive monitor/window IPC
    local gen = hl.get_config("general:layout")
    if gen ~= "scrolling" then
        return false
    end

    -- 2. Check if any special workspace is currently active/visible on the focused monitor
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

    -- 3. Check active window's workspace
    local active_win = hl.get_active_window()
    if active_win and active_win.workspace then
        if is_special_workspace(active_win.workspace.name) or is_special_workspace(active_win.workspace.id) then
            return false
        end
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
-- Ensures 1 column fills the usable monitor width, 2 columns strictly fill 100% in reciprocal tandem split,
-- and multiple columns default to half usable width (0.5), respecting manual user resizes.
local function balance_two_windows(ws_target, active_addr)
    if is_syncing then return end
    local target_ws = ws_target or get_current_workspace()
    if not target_ws or not is_scrolling_layout(target_ws) or not is_active_context_scrolling() then return end

    local cols = get_columns_on_workspace(target_ws)
    if #cols ~= 2 then return end

    local left_margin = get_left_margin()
    local usable_w = get_monitor_width() - left_margin - 12 - 10
    local c1 = cols[1]
    local c2 = cols[2]

    local active = active_addr or (hl.get_active_window() and hl.get_active_window().address)

    local is_c1 = false
    if active then
        for _, w in ipairs(c1.windows) do
            if w.address == active then is_c1 = true; break end
        end
    else
        is_c1 = true
    end

    local target_col = is_c1 and c1 or c2
    local other_col = is_c1 and c2 or c1

    -- Target fraction clamped to [0.20, 0.80]
    local target_frac = math.max(0.20, math.min(0.80, target_col.width / usable_w))
    local other_frac = 1.0 - target_frac

    is_syncing = true
    pcall(function()
        hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", target_frac)))
        hl.dispatch(hl.dsp.focus({ window = "address:" .. other_col.windows[1].address }))
        hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", other_frac)))
        if active then
            hl.dispatch(hl.dsp.focus({ window = "address:" .. active }))
        else
            hl.dispatch(hl.dsp.focus({ window = "address:" .. target_col.windows[1].address }))
        end

        -- Ensure ribbon origin is pinned to left_margin so both windows fill the screen completely
        local updated_cols = get_columns_on_workspace(target_ws)
        if #updated_cols > 0 and math.abs(updated_cols[1].x - left_margin) > 3 then
            local delta = left_margin - updated_cols[1].x
            hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
        end
    end)
    is_syncing = false
end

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

    local cols = get_columns_on_workspace(target_ws, exclude_addr)
    local count = #cols
    if count == 0 then return end

    local left_margin = get_left_margin()
    local usable_w = get_monitor_width() - left_margin - 12 - 10
    local first = cols[1]

    is_syncing = true
    pcall(function()
        local active_win = hl.get_active_window()
        local prev_active = active_win and active_win.address

        if count == 1 then
            -- 1 column: spans 100% full usable screen natively via fullscreen_on_one_column = true
            -- Align tape to left boundary if drifted
            if math.abs(first.x - left_margin) > 5 then
                local delta = left_margin - first.x
                hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
            end
        elseif count == 2 then
            local c1 = cols[1]
            local c2 = cols[2]
            local total_w = c1.width + c2.width + 10

            -- If one column is still at full screen (> 85%) from when it was single:
            if c1.width > usable_w * 0.85 or c2.width > usable_w * 0.85 then
                hl.dispatch(hl.dsp.layout("colresize all 0.5"))
            elseif math.abs(total_w - usable_w) > 25 then
                -- Two windows must strictly fill 100% of usable width without gaps or voids
                balance_two_windows(target_ws, prev_active)
            end

            -- Ensure ribbon starts flush with left_margin without resizing or focus bouncing
            local updated_cols = get_columns_on_workspace(target_ws)
            if #updated_cols > 0 and math.abs(updated_cols[1].x - left_margin) > 3 then
                local delta = left_margin - updated_cols[1].x
                hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
            end
        elseif count >= 3 then
            -- Multiple columns: default unresized columns to 0.5
            local any_resized = false
            for _, c in ipairs(cols) do
                for _, w in ipairs(c.windows) do
                    if user_resized_cols[w.address] then
                        any_resized = true
                        break
                    end
                end
                if any_resized then break end
            end

            if not any_resized then
                local needs_resize = false
                for _, c in ipairs(cols) do
                    if c.width > usable_w * 0.58 then
                        needs_resize = true
                        break
                    end
                end
                if needs_resize then
                    hl.dispatch(hl.dsp.layout("colresize all 0.5"))
                end
            end

            -- Ensure ribbon origin never leaves an empty gap on the left
            local updated_cols = get_columns_on_workspace(target_ws)
            if #updated_cols > 0 and updated_cols[1].x > left_margin + 5 then
                local delta = left_margin - updated_cols[1].x
                hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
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

    local left_margin = get_left_margin()
    local usable_w = get_monitor_width() - left_margin - 12 - 10
    local cols = get_columns_on_workspace(ws_target)

    if #cols == 2 then
        local c1 = cols[1]
        local c2 = cols[2]
        local is_c1 = false
        for _, w in ipairs(c1.windows) do
            if active_win.address == w.address then is_c1 = true; break end
        end
        local target = is_c1 and c1 or c2
        local other = is_c1 and c2 or c1

        local cur_frac = math.max(0.2, math.min(0.8, target.width / usable_w))
        local step = (dx > 0) and 0.04 or -0.04
        local new_target_frac = math.max(0.2, math.min(0.8, cur_frac + step))
        local new_other_frac = 1.0 - new_target_frac

        user_resized_workspace[ws_target] = true
        for _, w in ipairs(target.windows) do user_resized_cols[w.address] = true end
        for _, w in ipairs(other.windows) do user_resized_cols[w.address] = true end

        pcall(function()
            hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", new_target_frac)))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. other.windows[1].address }))
            hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", new_other_frac)))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. target.windows[1].address }))

            local updated_cols = get_columns_on_workspace(ws_target)
            if #updated_cols > 0 and math.abs(updated_cols[1].x - left_margin) > 5 then
                local delta = left_margin - updated_cols[1].x
                hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
            end
        end)
    else
        local cur_w = (active_win.size and active_win.size.x) or (usable_w * 0.5)
        local cur_frac = cur_w / usable_w
        local step = (dx > 0) and 0.05 or -0.05
        local new_frac = math.max(0.2, math.min(1.0, cur_frac + step))
        if active_win.address then
            user_resized_cols[active_win.address] = true
        end
        pcall(function()
            hl.dispatch(hl.dsp.layout(string.format("colresize %0.02f", new_frac)))
        end)
    end
end

-- 5. Bounded Ribbon Navigation (Mouse Wheel)
local function scroll_ribbon_left()
    if not is_active_context_scrolling() then return end
    local ws_target = get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local cols = get_columns_on_workspace(ws_target)
    if #cols <= 1 then return end

    local first_x = cols[1].x
    local left_margin = get_left_margin()

    -- Strict left boundary: leftmost column must NEVER exceed left_margin into void
    if first_x >= left_margin - 3 then
        if first_x > left_margin then
            local delta = left_margin - first_x
            pcall(function() hl.dispatch(hl.dsp.layout(string.format("move %+d", delta))) end)
        end
        return
    end

    hl.dispatch(hl.dsp.layout("move -col"))
    pcall(function()
        local post_cols = get_columns_on_workspace(ws_target)
        if #post_cols > 0 and post_cols[1].x > left_margin then
            local delta = left_margin - post_cols[1].x
            hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
        end
    end)
end

local function scroll_ribbon_right()
    if not is_active_context_scrolling() then return end
    local ws_target = get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local cols = get_columns_on_workspace(ws_target)
    if #cols <= 1 then return end

    local first_x = cols[1].x
    local last = cols[#cols]
    local last_right = last.x + last.width
    local left_margin = get_left_margin()
    local right_margin = get_monitor_width() - 12

    if first_x >= left_margin - 3 and last_right <= right_margin + 3 then
        return
    end

    if last_right <= right_margin + 3 then
        return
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
local function handle_mouse_resize_release()
    local ws_target = get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or not is_active_context_scrolling() then
        return
    end

    local cols = get_columns_on_workspace(ws_target)
    if #cols == 2 then
        local active_win = hl.get_active_window()
        balance_two_columns(ws_target, active_win)
    else
        local win = hl.get_active_window()
        if win and win.address then user_resized_cols[win.address] = true end
        sync_workspace_layout(ws_target)
    end
end

hl.bind(mainMod .. " + X", hl.dsp.window.resize(), { mouse = true, description = "hold to resize window" })
hl.bind(mainMod .. " + X", handle_mouse_resize_release, { release = true, description = "normalize layout on resize release" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "resize window with mouse" })
hl.bind(mainMod .. " + mouse:273", handle_mouse_resize_release, { release = true, description = "normalize layout on resize release" })
hl.bind(mainMod .. " + mouse:272", handle_mouse_resize_release, { release = true, description = "normalize layout on mouse move release" })

-- Mouse wheel ribbon scrolling
hl.bind(mainMod .. " + ALT + mouse_down", scroll_ribbon_right, { description = "scroll ribbon right with mouse wheel" })
hl.bind(mainMod .. " + ALT + mouse_up", scroll_ribbon_left, { description = "scroll ribbon left with mouse wheel" })

-- Emergency snap & Ribbon View Alignment
hl.bind(mainMod .. " + Home", function()
    local cols = get_columns_on_workspace()
    if #cols > 0 then
        local delta = get_left_margin() - cols[1].x
        hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
    end
end, { description = "snap ribbon to beginning" })
hl.bind(mainMod .. " + End", function()
    local cols = get_columns_on_workspace()
    if #cols > 0 then
        local last = cols[#cols]
        local right_margin = get_monitor_width() - 12
        local delta = right_margin - (last.x + last.width)
        hl.dispatch(hl.dsp.layout(string.format("move %+d", delta)))
    end
end, { description = "snap ribbon to end" })
hl.bind(mainMod .. " + BackSpace", function() hl.dispatch(hl.dsp.layout("fit active")) end, { description = "fit active window on screen" })

-- 7. Workspace Normalization Lifecycle Events
hl.on("window.active", function(w)
    if is_syncing then return end
    if not is_active_context_scrolling() then return end
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name)) or get_current_workspace()
    if not ws_target or not is_scrolling_layout(ws_target) or is_any_window_fullscreen(ws_target) then return end
    local cols = get_columns_on_workspace(ws_target)
    if #cols > 0 then
        local first_x = cols[1].x
        local left_margin = get_left_margin()
        local usable_w = get_monitor_width() - left_margin - 12 - 10

        -- If 2 columns exist:
        if #cols == 2 then
            local c1 = cols[1]
            local c2 = cols[2]
            local total_w = c1.width + c2.width + 10
            if not user_resized_workspace[ws_target] then
                local needs_resize = false
                for _, c in ipairs(cols) do
                    if c.width > usable_w * 0.58 or c.width < usable_w * 0.42 then
                        needs_resize = true
                        break
                    end
                end
                if needs_resize then
                    sync_workspace_layout(ws_target)
                    return
                end
            else
                -- Manual split: if total width doesn't fill the screen (void on sides), balance them
                if math.abs(total_w - usable_w) > 30 then
                    balance_two_columns(ws_target, w)
                    return
                end
            end
        elseif #cols >= 3 then
            local any_overexpanded = false
            for _, c in ipairs(cols) do
                local is_res = false
                for _, win in ipairs(c.windows) do
                    if user_resized_cols[win.address] then is_res = true; break end
                end
                if not is_res and c.width > usable_w * 0.58 then
                    any_overexpanded = true
                    break
                end
            end
            if any_overexpanded then
                sync_workspace_layout(ws_target)
                return
            end
        end

        -- Only normalize ribbon origin if there are at most 2 columns (which must fit on screen),
        -- or if the ribbon drifted into the void (> left_margin + 5) when multiple columns exist.
        -- NEVER reset tape offset when first_x < left_margin with 3+ columns, because off-screen
        -- translation is the foundational mechanic of ribbon navigation!
        -- Shift camera using 'move %+d', NEVER 'fit tobeg', so column widths are 100% preserved!
        if (#cols <= 2 and math.abs(first_x - left_margin) > 5) or (#cols > 2 and first_x > left_margin + 5) then
            local delta = left_margin - first_x
            pcall(function() hl.dispatch(hl.dsp.layout(string.format("move %+d", delta))) end)
        end
    end
end)

hl.on("window.open", function(w)
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name))
    if ws_target then
        user_resized_workspace[ws_target] = nil
    end
    sync_workspace_layout(ws_target)
end)

hl.on("window.close", function(w)
    local ws_target = (w and w.workspace and (w.workspace.id or w.workspace.name))
    local addr = (w and w.address)
    if ws_target then
        user_resized_workspace[ws_target] = nil
    end
    if addr then
        user_resized_cols[addr] = nil
    end
    sync_workspace_layout(ws_target, addr)
end)

hl.on("window.destroy", function()
    local cur_ws = get_current_workspace()
    if cur_ws then
        user_resized_workspace[cur_ws] = nil
    end
    sync_workspace_layout()
end)

-- Initial state sync on load (guarded to prevent no-monitor layout dispatch on cold boot)
if #hl.get_monitors() > 0 then
    pcall(sync_workspace_layout)
end
