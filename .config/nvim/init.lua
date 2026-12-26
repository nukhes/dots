vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.smartindent = true

if vim.fn.executable("clip") == 1 then
  vim.g.clipboard = {
    name = "clip",
    copy = {
      ["+"] = { "clip", "copy" },
      ["*"] = { "clip", "copy" },
    },
    paste = {
      ["+"] = { "clip", "paste" },
      ["*"] = { "clip", "paste" },
    },
    cache_enabled = 0,
  }
end

vim.opt.clipboard = "unnamedplus"
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.termguicolors = true
vim.opt.background = "dark"
