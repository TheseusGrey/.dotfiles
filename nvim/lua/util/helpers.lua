local M = {}

---Checks if nvim is currently running inside a git repo
---@return boolean
function M.is_git_repo()
  vim.fn.system("git rev-parse --is-inside-work-tree 2>/dev/null")
  return vim.v.shell_error == 0
end

---Finds the vault root for the current buffer (or cwd for an unnamed buffer).
---@return string|nil
function M.find_obsidian_vault()
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" then
    path = vim.fn.getcwd()
  else
    path = vim.fs.dirname(vim.fn.fnamemodify(path, ":p"))
  end

  -- vim.fs.parents() skips the starting path, so check it explicitly first.
  local dirs = { path }
  for parent in vim.fs.parents(path) do
    table.insert(dirs, parent)
  end

  for _, dir in ipairs(dirs) do
    if vim.fn.isdirectory(vim.fs.joinpath(dir, ".obsidian")) == 1 then
      return dir
    end
  end

  return nil
end

---Checks if nvim is currently running inside a obsidian vault
---@return boolean
function M.is_obsidian_vault()
  return M.find_obsidian_vault() ~= nil
end

--- Prepends a plugin path with the github url
---@param x string
---@return string
function M.gh(x)
  return "https://github.com/" .. x
end

--- Generates a UUID-like string, useful for semi unique keys
---@return string
function M.generate_uuid()
  local template = "xxxx-xxxx-xxxx-xxxx"
  math.randomseed(os.time() + os.clock() * 1000000)

  return string.gsub(template, "x", function()
    return string.format("%x", math.random(0, 15))
  end)
end

return M
