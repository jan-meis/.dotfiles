-- Browser links with an optional preference for the remote named upstream.
local M = {}

local function git(buf, args)
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" then return nil end
  local command = { "git", "-C", vim.fn.fnamemodify(path, ":h") }
  vim.list_extend(command, args)
  local result = vim.system(command, { text = true }):wait()
  if result.code == 0 then
    return vim.trim(result.stdout)
  end
end

local function remote_url(buf, remote)
  local url = git(buf, { "remote", "get-url", remote })
  if url and url ~= "" then return url end
end

local function select_remote(buf, prefer_upstream)
  local remotes = prefer_upstream ~= false and { "upstream", "origin" } or { "origin", "upstream" }
  for name in (git(buf, { "remote" }) or ""):gmatch("[^\n]+") do
    if not vim.tbl_contains(remotes, name) then remotes[#remotes + 1] = name end
  end
  for _, name in ipairs(remotes) do
    local url = remote_url(buf, name)
    if url then return name, url end
  end
end

function M.upstream(buf)
  return remote_url(buf or 0, "upstream")
end

local function open_commit(sha, url)
  if not sha or not sha:match("^%x+$") or sha:match("^0+$") then
    vim.notify("No committed change to open", vim.log.levels.WARN)
    return
  end
  -- Reuse git-blame's forge-specific URL handling without changing its globals.
  vim.ui.open(require("gitblame.git").get_commit_url(sha, url))
end

function M.open_commit(prefer_upstream)
  if vim.bo.filetype == "gitmessengerpopup" then
    -- Read only the scalar opener ID: the popup dictionary contains Vim funcrefs.
    local opener = vim.fn.eval("get(get(b:, '__gitmessenger_popup', {}), 'opener_bufnr', 0)")
    local sha
    for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
      sha = line:match("^%s*Commit:%s*(%x+)%s*$")
      if sha then break end
    end
    if opener == 0 or not vim.api.nvim_buf_is_valid(opener) then
      vim.notify("Git Messenger source buffer is no longer available", vim.log.levels.WARN)
      return
    end
    local url = (prefer_upstream ~= false and M.upstream(opener))
      or remote_url(opener, vim.g.gitblame_remote_name or "origin")
    if not url then
      vim.notify("No remote configured for this commit", vim.log.levels.WARN)
      return
    end
    open_commit(sha, url)
    return
  end

  local url = prefer_upstream ~= false and M.upstream()
  if not url then
    vim.cmd("GitBlameOpenCommitURL")
    return
  end
  require("gitblame").get_sha(function(sha) open_commit(sha, url) end)
end

local function local_default_commit()
  for _, branch in ipairs({ "main", "master" }) do
    local sha = git(0, { "rev-parse", "--verify", "--quiet", "refs/heads/" .. branch .. "^{commit}" })
    if sha then return sha end
  end
end

local function default_branch(remote)
  local prefix = "refs/remotes/" .. remote .. "/"
  local ref = git(0, { "symbolic-ref", "--quiet", prefix .. "HEAD" })
  if ref and vim.startswith(ref, prefix) then return ref:sub(#prefix + 1) end
  -- Use only local metadata; never fetch or change the checked-out branch.
  for _, base in ipairs({ prefix, "refs/heads/" }) do
    for _, name in ipairs({ "main", "master" }) do
      if git(0, { "rev-parse", "--verify", "--quiet", base .. name .. "^{commit}" }) then
        return name
      end
    end
  end
end

local function url_encode(value)
  return (value:gsub("[^%w%-%._~/]", function(char)
    return ("%%%02X"):format(char:byte())
  end))
end

local function open_branch_link(prefer_upstream, local_tip)
  local l1, l2 = vim.fn.line("v"), vim.fn.line(".")
  if vim.fn.mode():find("[vV\22]") then
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
    if l1 > l2 then l1, l2 = l2, l1 end
  else
    l1 = l2
  end

  local root = git(0, { "rev-parse", "--show-toplevel" })
  if not root then
    vim.notify("Current file is not in a Git repository", vim.log.levels.WARN)
    return
  end
  local remote, remote_url_value = select_remote(0, prefer_upstream)
  if not remote then
    vim.notify("No remote configured for this file", vim.log.levels.WARN)
    return
  end
  local ref
  if local_tip then
    ref = local_default_commit()
  else
    ref = default_branch(remote)
  end
  if not ref then
    local message = local_tip and "No local main or master branch found"
      or ("Cannot detect default branch; run git remote set-head " .. remote .. " -a")
    vim.notify(message, vim.log.levels.WARN)
    return
  end
  local path = vim.api.nvim_buf_get_name(0):sub(#root + 2)
  -- Call the GitHub handler directly to use exactly the requested branch/SHA
  -- with a line anchor, without GBrowse's range-based ref resolution.
  local url = vim.fn["rhubarb#FugitiveUrl"]({ remote = remote_url_value,
    commit = url_encode(ref), path = url_encode(path), type = "blob", line1 = l1, line2 = l2 })
  if url == "" then
    vim.notify("No GitHub URL handler for " .. remote_url_value, vim.log.levels.WARN)
    return
  end
  vim.fn.setreg("+", url)
  vim.ui.open(url)
end

function M.open_default_branch(prefer_upstream)
  open_branch_link(prefer_upstream, false)
end

function M.open_local_default_link(prefer_upstream)
  open_branch_link(prefer_upstream, true)
end

return M
