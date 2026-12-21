-- bootstrap lazy.nvim, LazyVim and your plugins
require("config.lazy")
package.path = vim.fn.expand("~/.config/theme/generated") .. "/?.lua;" .. package.path
local c = require("colors")

vim.api.nvim_set_hl(0, "Comment", { fg = c.comment, italic = true })
