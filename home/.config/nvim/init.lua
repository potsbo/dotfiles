-- lua/config/autocmds.lua に置かない。LazyVim はそれを VeryLazy で読み、UIEnter に間に合わない。
require("config.program_resume")
require("config.lazy")
vim.opt.swapfile = false
