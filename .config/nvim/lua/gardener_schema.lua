local M = {}

M.path = vim.fn.expand("~/.cache/gardener/shoot.schema.json")
local shoot = "com.github.gardener.gardener.pkg.apis.core.v1beta1.Shoot"

local function is_yaml(bufnr)
    local filetype = vim.bo[bufnr].filetype
    return filetype == "yaml" or filetype:match("^yaml%.") ~= nil
end

local function is_shoot(bufnr)
    if not is_yaml(bufnr) then return false end

    local version, kind
    for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
        local key, value = line:match("^(%w+):%s*(.-)%s*$")
        if key == "apiVersion" or key == "kind" then
            value = value:gsub("%s+#.*$", ""):gsub("^['\"](.-)['\"]$", "%1")
            -- Do not apply a single-resource schema to multi-document edits.
            if key == "apiVersion" then
                if version then return false end
                version = value
            else
                if kind then return false end
                kind = value
            end
        end
    end
    return version == "core.gardener.cloud/v1beta1" and kind == "Shoot"
end

-- Register only readable schemas, so a fresh machine needs no cached file.
local function apply()
    if vim.fn.filereadable(M.path) == 0 then return end

    local patterns = {}
    for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(bufnr) and is_shoot(bufnr) then
            patterns[#patterns + 1] = vim.uri_from_bufnr(bufnr)
        end
    end
    local settings = {
        yaml = {
            schemas = { [M.path] = patterns },
        },
    }
    vim.lsp.config("yamlls", { settings = settings })
    for _, client in ipairs(vim.lsp.get_clients({ name = "yamlls" })) do
        client.settings = vim.tbl_deep_extend("force", client.settings or {}, settings)
        client:notify("workspace/didChangeConfiguration", { settings = client.settings })
        client:notify("workspace/didChangeWatchedFiles", {
            changes = { { uri = vim.uri_from_fname(M.path), type = 2 } },
        })
    end
end

function M.setup()
    local group = vim.api.nvim_create_augroup("GardenerShootSchema", { clear = true })
    vim.api.nvim_create_autocmd({ "FileType", "BufReadPost", "BufWritePost" }, {
        group = group,
        callback = function(args)
            if args.event == "FileType" or is_yaml(args.buf) then apply() end
        end,
    })
    vim.api.nvim_create_autocmd("LspAttach", {
        group = group,
        callback = function(args)
            local client = vim.lsp.get_client_by_id(args.data.client_id)
            if client and client.name == "yamlls" then apply() end
        end,
    })
    apply()
end

local function warn(message)
    vim.notify("Gardener schema: " .. message, vim.log.levels.WARN)
    return false
end

-- Run manually from a Gardener checkout; never contacts the cluster at startup.
-- :lua RefreshGardenerShootSchema()
-- :lua RefreshGardenerShootSchema("/path/to/garden/kubeconfig")
---@param kubeconfig? string
---@return boolean
function RefreshGardenerShootSchema(kubeconfig)
    local root = vim.fs.root(0, { ".git" }) or vim.fn.getcwd()
    kubeconfig = vim.fn.expand(kubeconfig or (root .. "/dev-setup/kubeconfigs/virtual-garden/kubeconfig"))
    if vim.fn.filereadable(kubeconfig) == 0 then
        return warn("kubeconfig not found: " .. kubeconfig)
    end
    if vim.fn.executable("kubectl") == 0 then
        return warn("kubectl is not installed")
    end

    local ok, result = pcall(function()
        return vim.system({
            "kubectl", "--kubeconfig=" .. kubeconfig, "--request-timeout=10s", "get", "--raw", "/openapi/v2",
        }, { text = true, timeout = 15000 }):wait()
    end)
    if not ok then return warn(tostring(result)) end
    if result.code ~= 0 then
        return warn("kubectl failed: " .. vim.trim(result.stderr or ("exit " .. result.code)))
    end

    local decoded, document = pcall(vim.json.decode, result.stdout or "")
    if not decoded or type(document) ~= "table" or type(document.definitions) ~= "table"
        or type(document.definitions[shoot]) ~= "table" then
        return warn("response does not contain the Gardener Shoot OpenAPI definition")
    end

    -- OpenAPI's int-or-string format is not understood by JSON Schema validators.
    document.definitions["io.k8s.apimachinery.pkg.util.intstr.IntOrString"] = {
        anyOf = { { type = "integer" }, { type = "string" } },
    }
    local schema = {
        ["$schema"] = "http://json-schema.org/draft-07/schema#",
        ["$ref"] = "#/definitions/" .. shoot,
        title = "Gardener Shoot (core.gardener.cloud/v1beta1)",
        definitions = document.definitions,
    }

    -- Replace atomically, retaining the last good schema if fetching/writing fails.
    local temporary = M.path .. ".tmp." .. vim.uv.os_getpid()
    local saved, err = pcall(function()
        vim.fn.mkdir(vim.fs.dirname(M.path), "p")
        assert(vim.fn.writefile({ vim.json.encode(schema) }, temporary) == 0, "could not write schema")
        local renamed, rename_err = vim.uv.fs_rename(temporary, M.path)
        assert(renamed, rename_err)
    end)
    if not saved then
        vim.fn.delete(temporary)
        return warn("could not save schema: " .. tostring(err))
    end

    M.setup()
    vim.notify("Gardener Shoot schema saved to " .. M.path, vim.log.levels.INFO)
    return true
end

return M
