-- Python. The base comes from `lazyvim.plugins.extras.lang.python`
-- (basedpyright + ruff + venv-selector + dap-python + neotest-python).
-- `vim.g.lazyvim_python_lsp` is set in lua/config/options.lua.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        basedpyright = {
          settings = {
            basedpyright = {
              -- ruff owns import sorting and lint diagnostics; don't duplicate.
              disableOrganizeImports = true,
              analysis = {
                -- "recommended" is basedpyright's strictest preset and is very loud
                -- on untyped third-party code. "standard" matches pyright's default.
                typeCheckingMode = "standard",
                autoImportCompletions = true,
                autoSearchPaths = true,
                useLibraryCodeForTypes = true,
                diagnosticMode = "openFilesOnly",
                inlayHints = {
                  variableTypes = true,
                  callArgumentNames = true,
                  functionReturnTypes = true,
                  genericTypes = false,
                },
              },
            },
          },
        },
        ruff = {
          init_options = {
            settings = {
              lineLength = 100,
              lint = {
                extendSelect = { "I", "UP", "B", "SIM" },
              },
            },
          },
        },
      },
    },
  },

  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        python = { "ruff_fix", "ruff_format", "ruff_organize_imports" },
      },
    },
  },

  -- Typed strictness on demand rather than always-on.
  {
    "mfussenegger/nvim-lint",
    optional = true,
    opts = {
      linters_by_ft = {
        -- mypy is opt-in: uncomment if you want it on every save.
        -- python = { "mypy" },
      },
    },
  },

  {
    "linux-cultist/venv-selector.nvim",
    opts = {
      settings = {
        options = {
          -- Pick up uv / poetry / plain .venv layouts as well as project-local ones.
          notify_user_on_venv_activation = true,
        },
      },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "python", "toml", "ninja", "rst" } },
  },
}
