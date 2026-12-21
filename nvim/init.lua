local helpers = require("util.helpers")
local gh = helpers.gh
local is_git_repo = helpers.is_git_repo

require("config.options")
require("config.terminal")

-- Core Plugin List
vim.pack.add({
  { src = gh("AlexvZyl/nordic.nvim") },
  { src = gh("L3MON4D3/LuaSnip") },
  { src = gh("akinsho/bufferline.nvim") },
  { src = gh("archie-judd/blink-cmp-words") },
  { src = gh("catppuccin/nvim") },
  { src = gh("echasnovski/mini.ai") },
  { src = gh("echasnovski/mini.surround") },
  { src = gh("j-hui/fidget.nvim") },
  { src = gh("folke/flash.nvim") },
  { src = gh("folke/lazydev.nvim") },
  { src = gh("folke/persistence.nvim") },
  { src = gh("folke/snacks.nvim") },
  { src = gh("folke/which-key.nvim") },
  { src = gh("mason-org/mason.nvim") },
  { src = gh("moyiz/blink-emoji.nvim") },
  { src = gh("mfussenegger/nvim-dap") },
  { src = gh("mfussenegger/nvim-jdtls") },
  { src = gh("igorlfs/nvim-dap-view") },
  { src = gh("neovim/nvim-lspconfig") },
  { src = gh("numToStr/FTerm.nvim") },
  { src = gh("nvim-lua/plenary.nvim") },
  { src = gh("nvim-lualine/lualine.nvim") },
  { src = gh("oribarilan/lensline.nvim") },
  { src = gh("nvim-mini/mini.pairs"), version = "stable" },
  { src = gh("nvim-tree/nvim-web-devicons") },
  { src = gh("nvim-treesitter/nvim-treesitter"), version = "main" },
  { src = gh("nvim-treesitter/nvim-treesitter-textobjects"), version = "main" },
  { src = gh("rafamadriz/friendly-snippets") },
  { src = gh("saghen/blink.cmp"), version = vim.version.range("1.*") },
  { src = gh("stevearc/conform.nvim") },
  { src = gh("stevearc/oil.nvim") },
  { src = gh("williamboman/mason-lspconfig.nvim") },
  { src = gh("obsidian-nvim/obsidian.nvim"), version = vim.version.range("*") },
  { src = gh("oflisback/obsidian-bridge.nvim") },
  { src = gh("MunsMan/kitty-navigator.nvim") },
  { src = gh("OXY2DEV/markview.nvim") },
})

-- Use a local checkout of present.nvim when available.
local present_path = vim.fn.expand("~/Projects/present.nvim")
if vim.fn.isdirectory(present_path) == 1 then
  vim.opt.runtimepath:prepend(present_path)
else
  vim.pack.add({
    { src = gh("TheseusGrey/present.nvim") },
  })
end

if is_git_repo() then
  vim.pack.add({
    { src = gh("benomahony/oil-git.nvim") },
  })
end

require("plugins.colorscheme")
require("plugins.ui")
require("plugins.editor")
require("plugins.lsp")
require("plugins.debug")

require("config.keymaps")
require("config.autocmds")

require("config.markdown").setup()
