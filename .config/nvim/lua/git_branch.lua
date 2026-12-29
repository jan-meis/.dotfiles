-- Resolve review bases using local Git metadata only; never fetch implicitly.
local M = {}

local function git(cwd, args)
  local result = vim.system(vim.list_extend({ "git", "-C", cwd }, args), { text = true }):wait()
  if result.code == 0 then return vim.trim(result.stdout) end
end

local function repository()
  local directories = {}
  if vim.fn.exists("*FugitiveWorkTree") == 1 then
    local ok, root = pcall(vim.fn.FugitiveWorkTree)
    if ok and type(root) == "string" and root ~= "" then directories[#directories + 1] = root end
  end
  local file = vim.api.nvim_buf_get_name(0)
  if file ~= "" and not file:match("^%w+://") then
    directories[#directories + 1] = vim.fn.fnamemodify(file, ":h")
  end
  directories[#directories + 1] = vim.fn.getcwd()
  for _, directory in ipairs(directories) do
    local root = git(directory, { "rev-parse", "--show-toplevel" })
    if root and root ~= "" then return root end
  end
end

-- Branch creation records distinguish a stacked branch from changes inherited
-- from its parent. Do not guess from nearby branches: they may be unrelated.
-- After a rebase, an old creation commit is ignored unless still in HEAD.
local function creation_point(root, branch)
  if not branch then return end
  local log = git(root, { "reflog", "show", "--format=%H%x09%gs", branch }) or ""
  for line in log:gmatch("[^\n]+") do
    local commit = line:match("^(%x+)\tbranch: Created from ")
    if commit and git(root, { "merge-base", "--is-ancestor", commit, "HEAD" }) then
      return commit
    end
  end
end

-- A same-name tracking branch is usually the push destination, not the PR base.
-- A different tracked branch (e.g. a release branch) is an explicit base hint.
-- Otherwise prefer the canonical upstream remote, then origin, other remotes,
-- and finally local main/master. Remote HEAD takes precedence over name guesses.
function M.resolve(root)
  root = root or repository()
  if not root then return nil, "Current buffer/cwd is not in a Git repository" end
  local candidates, seen = {}, {}
  local function add(ref)
    if ref and ref ~= "" and not seen[ref] then
      seen[ref] = true
      candidates[#candidates + 1] = ref
    end
  end
  local branch = git(root, { "symbolic-ref", "--quiet", "HEAD" })
  local tracked_base
  if branch then
    local tracked = git(root, { "for-each-ref", "--format=%(upstream)", branch })
    local merge = git(root, { "config", "--get", "branch." .. branch:sub(12) .. ".merge" })
    if merge and merge ~= branch and tracked and tracked ~= "" then
      tracked_base = tracked
      add(tracked)
    end
  end
  local created = creation_point(root, branch)

  local remotes = vim.split(git(root, { "remote" }) or "", "\n", { trimempty = true })
  table.sort(remotes)
  local ordered = { "upstream", "origin" }
  for _, remote in ipairs(remotes) do
    if remote ~= "upstream" and remote ~= "origin" then ordered[#ordered + 1] = remote end
  end
  for _, remote in ipairs(ordered) do
    local prefix = "refs/remotes/" .. remote .. "/"
    local default = git(root, { "symbolic-ref", "--quiet", prefix .. "HEAD" })
    if default then
      add(default)
    else
      add(prefix .. "main")
      add(prefix .. "master")
    end
  end
  add("refs/heads/main")
  add("refs/heads/master")

  for _, ref in ipairs(candidates) do
    if git(root, { "rev-parse", "--verify", "--quiet", ref .. "^{commit}" }) then
      -- Reflogs can retain the actual fork point after a base branch is rebased.
      local base = git(root, { "merge-base", "--fork-point", ref, "HEAD" })
        or git(root, { "merge-base", ref, "HEAD" })
      if base and base ~= "" then
        if ref ~= tracked_base and created and created ~= base
          and git(root, { "merge-base", "--is-ancestor", base, created }) then
          -- Only narrow the default range, never widen it to an older creation
          -- point. The parent branch may have moved or been deleted since then.
          local parents = git(root, { "for-each-ref", "--points-at", created, "--format=%(refname)", "refs/heads/" }) or ""
          local parent
          for name in parents:gmatch("[^\n]+") do
            if name ~= branch then parent = name break end
          end
          return { root = root, ref = parent or "branch creation", commit = created }
        end
        return { root = root, ref = ref, commit = base }
      end
    end
  end
  return nil, "No review base found; fetch the base remote or configure a different tracked base branch"
end

function M.review()
  local base, err = M.resolve()
  if not base then
    vim.notify(err, vim.log.levels.ERROR)
    return
  end
  vim.notify("Review base: " .. base.ref .. " (" .. base.commit:sub(1, 12) .. ")")
  -- Explicit commit endpoints exclude staged, unstaged, and untracked changes.
  vim.cmd("DiffviewOpen -C" .. vim.fn.fnameescape(base.root) .. " " .. base.commit .. "..HEAD")
end

return M
