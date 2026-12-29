-- Bridge COQ's completion mode and which-key's native register previews.
local M = {}
local configured = false
local show = '<Cmd>lua require("which-key").show({ keys = "<C-r>", mode = "i" })<CR>'

function M.keys()
    local cancel = vim.fn.pumvisible() == 1 and "<C-e>" or ""
    -- Keep macros native. Fast typing and which-key's replay already have the
    -- register key queued, so those should not reopen the picker either.
    if vim.fn.reg_recording() ~= "" or vim.fn.reg_executing() ~= ""
        or vim.fn.getchar(1) ~= 0 then return cancel .. "<C-r>" end
    return cancel .. show
end

function M.setup()
    if configured then return end
    configured = true

    -- COQ installs its defaults asynchronously. Restore our mapping immediately
    -- after those defaults are applied rather than relying on timer ordering.
    local nvim_options = require("coq.nvim_options")
    local apply = nvim_options.apply
    nvim_options.apply = function(...)
        local mapping
        for _, candidate in ipairs(vim.api.nvim_get_keymap("i")) do
            if vim.keycode(candidate.lhs) == "\18" then mapping = candidate; break end
        end
        apply(...)
        if mapping then vim.fn.mapset("i", false, mapping) end
        nvim_options.apply = apply
    end

    -- Neovim bypasses Ctrl-R mappings in CTRL-X completion mode. Intercept only
    -- that case, cancel completion, then run the same register-paste sequence.
    vim.on_key(function(key)
        if key == "\18" and vim.fn.pumvisible() == 1
            and vim.api.nvim_get_mode().mode:sub(1, 1) == "i" then
            vim.api.nvim_feedkeys(vim.keycode(M.keys()), "in", false)
            return ""
        end
    end, vim.api.nvim_create_namespace("register_paste"))
end

return M
