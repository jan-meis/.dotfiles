-- Keyboard repeat: higher rate = faster repeat; lower delay = starts repeating sooner.
hl.config({
    input = {
        repeat_rate = 40,
        repeat_delay = 200,
        -- Give F13-F24 real keysyms; keyd maps Caps Lock -> F13.
        -- Without this, the F13 keycode resolves to NoSymbol and terminal
        -- apps (kitty) never see the key at all.
        kb_options = "fkeys:basic_13-24",
        touchpad = {
            -- Ignore touchpad taps/motion while typing.
            disable_while_typing = true,
        },
    },
})
-- hl.animation({ leaf = "workspaces", enabled = false })

-- Workspace switch: speed = duration in 100ms units (lower = faster).
-- All three leaves are set because workspacesIn/Out are explicitly set by
-- Hyprland's defaults, so they would not inherit from "workspaces".
hl.animation({ leaf = "workspaces",    enabled = true, speed = 1.2, bezier = "default" })
hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 1.2, bezier = "default" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.2, bezier = "default" })

-- Kitty remembers its last window state in ~/.cache/kitty/main.json. If it was
-- ever closed maximized, every new kitty asks the compositor to maximize on
-- startup, so it covers the previous window instead of tiling. Ignore that
-- request: the window still tiles normally, and compositor-side maximize
-- keybinds keep working.
hl.window_rule({
    name = "kitty-no-client-maximize",
    match = { class = "^kitty$" },
    suppress_event = "maximize",
})
