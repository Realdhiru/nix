-- ==================== INPUT ====================

-- https://wiki.hypr.land/Configuring/Variables/#input
hl.config({
    input = {
        kb_layout     = os.getenv("HYPR_KEYBOARD_LAYOUT") or "us",
        follow_mouse  = 1,
        -- Closing a window focuses the one under the cursor, not the layout neighbour.
        focus_on_close = 1,
        sensitivity   = 0.5, -- -1.0 - 1.0, 0 means no modification.
        accel_profile = "adaptive",
        scroll_factor = 1.5,
        touchpad      = {
            natural_scroll = true,
        },
    },
    gestures = {
        workspace_swipe_forever = true,
    },
})
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
-- Dedicated configuration for KDE Connect virtual pointer:
-- Disables non-linear adaptive acceleration curve to prevent erratic flinging/jitter over Wi-Fi
hl.config({
    device = {
        {
            name = "unknown-device",
            sensitivity = 0.0,
            accel_profile = "flat",
        },
    },
})

-- Keyboard workspace switches leave focus on the workspace's last window even when the
-- cursor rests on another one (no_warps keeps the cursor still), so a close keybind hit the
-- wrong window. After any switch, focus the window under the cursor (special, then floating, first).
-- special_only: when a special workspace opens, only consider its own windows. Focusing a
-- window on a normal workspace would hide the special workspace again (empty ones included).
local function focus_under_cursor(special_only)
    local c = hl.get_cursor_pos()
    if not c then return end
    local best, best_rank
    for _, w in ipairs(hl.get_windows()) do
        if w.mapped and not w.hidden and w.workspace and w.workspace.visible and w.at and w.size
            and (not special_only or w.workspace.special)
            and c.x >= w.at.x and c.x < w.at.x + w.size.x
            and c.y >= w.at.y and c.y < w.at.y + w.size.y then
            local rank = (w.workspace.special and 2 or 0) + (w.floating and 1 or 0)
            if not best or rank > best_rank then best, best_rank = w, rank end
        end
    end
    if best and not best.active then
        hl.dispatch(hl.dsp.focus({ window = "address:" .. best.address }))
    end
end
hl.on("workspace.active", function() focus_under_cursor(false) end)
hl.on("workspace.special_active", function() focus_under_cursor(true) end)
-- Closing/moving a window out from under a resting cursor: follow_mouse only reacts to motion,
-- so focus stays on the layout neighbour. Refocus the window under the cursor after the change.
hl.on("window.close", function() focus_under_cursor(false) end)
hl.on("window.move_to_workspace", function() focus_under_cursor(false) end)
