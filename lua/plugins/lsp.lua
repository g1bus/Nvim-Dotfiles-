-- Shared LSP / tooling behaviour for every language.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      inlay_hints = { enabled = true },
      codelens = { enabled = true },
      document_highlight = { enabled = true },
      diagnostics = {
        underline = true,
        update_in_insert = false,
        severity_sort = true,
        virtual_text = {
          spacing = 4,
          source = "if_many",
          prefix = "●",
        },
      },
    },
  },

  -- Mason only auto-installs LSP servers. Formatters, linters and debug adapters
  -- have to be named explicitly. Everything here resolves to a GitHub release or a
  -- PyPI wheel -- nothing that needs npm, which is not installed.
  {
    "mason-org/mason.nvim",
    opts = {
      ensure_installed = {
        -- rust
        "rust-analyzer",
        "codelldb",
        "taplo",
        -- python
        "basedpyright",
        "ruff",
        "debugpy",
        "mypy",
        -- shell / lua / misc
        "stylua",
        "shfmt",
        "shellcheck",
        "hyprls",
        -- bash-language-server is an npm package: without npm Mason retried (and
        -- failed) it on every start. shellcheck + shfmt still cover shell files.
      },
    },
  },

  -- Hyprland config files (~/.config/hypr/*.conf) get a real language server.
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        hyprls = {},
      },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      ensure_installed = { "hyprlang", "bash", "fish", "ini", "json", "yaml", "regex" },
    },
  },
}
