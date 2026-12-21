-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- LazyVim extra switches. These must live here (not in lua/plugins/*) because the
-- extras read them while lazy.nvim is still collecting the plugin spec.

-- Python: basedpyright + ruff. LazyVim defaults to `pyright`, which Mason can only
-- install through npm -- and npm is not installed on this machine. basedpyright is
-- a PyPI package, is a strict superset of pyright, and needs no node toolchain.
vim.g.lazyvim_python_lsp = "basedpyright"
vim.g.lazyvim_python_ruff = "ruff"

-- Rust: let rust-analyzer own diagnostics (the alternative is "bacon-ls").
vim.g.lazyvim_rust_diagnostics = "rust-analyzer"

-- Qt/QML tooling is not on $PATH as `qmlls`/`qmlformat` on Arch, so point at the
-- real Qt6 bin dir. Used by lua/plugins/lang-qml.lua.
vim.env.QML_IMPORT_PATH = vim.env.QML_IMPORT_PATH or "/usr/lib/qt6/qml"

vim.opt.relativenumber = true
vim.opt.wrap = false
vim.opt.scrolloff = 8
vim.opt.confirm = true
