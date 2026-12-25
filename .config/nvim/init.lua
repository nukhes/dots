vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.smartindent = true
if vim.fn.executable("termux-clip") == 1 then
  vim.g.clipboard = {
    name = "termux-clip",
    copy = {
      ["+"] = { "termux-clip", "copy" },
      ["*"] = { "termux-clip", "copy" },
    },
    paste = {
      ["+"] = { "termux-clip", "paste" },
      ["*"] = { "termux-clip", "paste" },
    },
    cache_enabled = 0,
  }
end
vim.opt.clipboard = "unnamedplus"
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.termguicolors = true
vim.opt.background = "dark"
