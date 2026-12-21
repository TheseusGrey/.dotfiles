-- Markdown/PKM setup: obsidian.nvim, markview.nvim and present.nvim.
local helpers = require("util.helpers")
local keymaps = require("util.keymaps")
local map = vim.keymap.set

local M = {}

local obsidian_configured = false

---Markview resets the window conceal level when it lets go of a buffer.
---Restore the usual level so wiki links keep working in vault notes.
local function restore_conceal(_, wins)
  for _, win in ipairs(wins) do
    if vim.api.nvim_win_is_valid(win) then
      vim.wo[win].conceallevel = 2
    end
  end
end

local ai_filetypes = { "codecompanion", "avante" }

local function should_preview(ft)
  return vim.list_contains(ai_filetypes, ft) or (ft == "markdown" and vim.g.markview_markdown == true)
end

---Markdown preview is opt-in via <leader>tm. AI chat buffers get it by default.
function M.setup_markview()
  vim.g.markview_markdown = false

  require("markview").setup({
    preview = {
      filetypes = { "codecompanion", "avante" },
      ignore_buftypes = { "nofile" },
      condition = function(buf)
        return should_preview(vim.bo[buf].filetype)
      end,
      callbacks = {
        on_detach = restore_conceal,
        on_disable = restore_conceal,
      },
    },
  })

  -- Chat buffers often get their filetype after the buffer was created, which
  -- is too late for markview's own BufEnter hook.
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("dotfiles_markview", { clear = true }),
    callback = function(ev)
      if not should_preview(ev.match) then
        return
      end
      local markview = require("markview")
      if not require("markview.state").buf_attached(ev.buf) then
        markview.actions.attach(ev.buf)
      end
    end,
  })
end

function M.setup_present()
  require("present").setup({
    integrations = {
      markview = true,
    },
  })

  map("n", keymaps.present("s"), "<CMD>PresentStart<CR>", { desc = "Presentation Start" })
  map("n", keymaps.present("r"), "<CMD>PresentResume<CR>", { desc = "Presentation Resume" })
end

---Set up obsidian.nvim only once we're actually in a vault. This also covers
---opening a vault note from a different cwd or `:cd`-ing into a vault later.
---@return boolean configured
function M.setup_obsidian()
  if obsidian_configured then
    return true
  end

  local vault = helpers.find_obsidian_vault()
  if not vault then
    return false
  end

  obsidian_configured = true

  local ui = require("util.ui")
  local name = vim.fn.fnamemodify(vault, ":t")

  require("obsidian").setup({
    legacy_commands = false,
    workspaces = {
      { name = name, path = vault },
      {
        name = "personal",
        path = "~/Projects/LoreStore", -- Ensure this points exactly to your vault
      },
    },

    daily_notes = {
      enabled = false,
    },

    link = {
      auto_update = true,
    },

    footer = {
      enabled = true,
      format = "{{properties}} properties  {{words}} words  {{chars}} chars",
      hl_group = "Comment",
      separator = string.rep("─", ui.screen().width),
    },

    new_notes_location = "current_dir",
    templates = {
      folder = "_templates",
    },

    frontmatter = {
      enabled = true,
      sort = { "id", "aliases", "tags" },
      func = function(note)
        if note.title then
          note:add_alias(note.title)
        end

        local out = { id = note.id, aliases = note.aliases, tags = note.tags }

        -- `note.metadata` contains any manually added fields in the frontmatter.
        -- So here we just make sure those fields are kept in the frontmatter.
        if note.metadata ~= nil and not vim.tbl_isempty(note.metadata) then
          for k, v in pairs(note.metadata) do
            out[k] = v
          end
        end

        return out
      end,
    },

    picker = {
      name = "snacks.picker",
    },
  })

  require("obsidian-bridge").setup()

  require("which-key").add({
    { "<leader>o", group = "+obsidian", desc = "" },
  })

  map("n", keymaps.obsidian("t"), "<CMD>Obsidian template<CR>", { desc = "Obsidian: insert Template" })
  map(
    "n",
    keymaps.obsidian("T"),
    "<CMD>Obsidian new_note_from_template<CR>",
    { desc = "Obsidian: new note from Template" }
  )
  map("n", keymaps.obsidian("s"), "<CMD>Obsidian tags<CR>", { desc = "Obsidian: Search tags" })

  return true
end

function M.setup()
  M.setup_markview()
  M.setup_present()

  if M.setup_obsidian() then
    return
  end

  local group = vim.api.nvim_create_augroup("dotfiles_obsidian_vault", { clear = true })
  vim.api.nvim_create_autocmd({ "BufEnter", "DirChanged" }, {
    group = group,
    callback = function()
      if M.setup_obsidian() then
        vim.api.nvim_del_augroup_by_id(group)
      end
    end,
  })
end

return M
