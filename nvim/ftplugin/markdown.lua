local keymaps = require("util.keymaps")
local map = vim.keymap.set

vim.cmd("iabbrev <buffer> -= —")

-- Markview is opt-in for markdown. AI chat buffers are previewed automatically,
-- but normal notes (including vault notes) are only previewed after this toggle.
map("n", keymaps.toggle("m"), function()
  local enable = vim.g.markview_markdown ~= true
  vim.g.markview_markdown = enable

  local markview = require("markview")
  local state = require("markview.state")

  for _, buf in ipairs(state.get_attached_buffers()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "markdown" then
      markview.actions.detach(buf)
    end
  end

  if enable then
    markview.actions.attach(vim.api.nvim_get_current_buf())
  end
end, { buffer = true, desc = "Toggle Markview preview for markdown" })

-- MARKDOWN SPECIFIC CONFIG --
vim.opt_local.wrap = true
vim.opt_local.linebreak = true
vim.opt_local.textwidth = 0
vim.opt_local.wrapmargin = 0
vim.opt_local.colorcolumn = "85"
vim.opt_local.conceallevel = 2
