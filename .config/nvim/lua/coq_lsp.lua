-- COQ v2 can query from InsertCharPre before the trigger character is inserted.
-- Keep this shim local to our config rather than modifying the installed plugin.
local M = {}
local configured = false

function M.setup()
    if configured then return end
    configured = true

    local statsd = require("coq.lib.index.rank.statsd")
    local score = statsd.score
    statsd.score = function(prepared, item)
        local ranked = score(prepared, item)
        if item.meta.source == "lsp" and not item.meta.always_on_top then
            ranked = ranked + statsd.ALWAYS_TOP
        end
        return ranked
    end

    local events = require("coq.completions.events")
    local new = events.new
    events.new = function()
        local channels = new()
        vim.api.nvim_create_autocmd({ "TextChangedI", "TextChangedP" }, {
            group = vim.api.nvim_create_augroup("coq_lsp_trigger", { clear = true }),
            callback = function(args)
                if not vim.bo[args.buf].modifiable or vim.bo[args.buf].buftype == "prompt" then return end
                local row, col = unpack(vim.api.nvim_win_get_cursor(0))
                local before = vim.api.nvim_buf_get_lines(args.buf, row - 1, row, false)[1]:sub(1, col)
                for _, client in ipairs(vim.lsp.get_clients({ bufnr = args.buf, method = "textDocument/completion" })) do
                    local provider = client.server_capabilities.completionProvider
                    for _, char in ipairs(provider and provider.triggerCharacters or {}) do
                        if char ~= "" and vim.endswith(before, char) then
                            -- Automatic: preserve COQ's skip_after/always/dedup checks.
                            channels.trigger.replace({ manual = false })
                            return
                        end
                    end
                end
            end,
        })
        return channels
    end
end

return M
