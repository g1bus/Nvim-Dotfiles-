-- Rust. The heavy lifting comes from `lazyvim.plugins.extras.lang.rust`
-- (rustaceanvim + crates.nvim + codelldb); this file tunes it.
return {
  {
    "mrcjkb/rustaceanvim",
    opts = {
      server = {
        default_settings = {
          ["rust-analyzer"] = {
            check = {
              command = "clippy",
              extraArgs = { "--no-deps" },
            },
            inlayHints = {
              bindingModeHints = { enable = false },
              closureReturnTypeHints = { enable = "with_block" },
              lifetimeElisionHints = { enable = "skip_trivial", useParameterNames = true },
              parameterHints = { enable = true },
              typeHints = { enable = true },
            },
            completion = {
              callable = { snippets = "fill_arguments" },
              fullFunctionSignatures = { enable = true },
            },
            imports = {
              granularity = { group = "module" },
              prefix = "self",
            },
            lens = {
              enable = true,
              implementations = { enable = true },
              references = { adt = { enable = true }, method = { enable = true } },
            },
          },
        },
        on_attach = function(_, bufnr)
          local map = function(lhs, rhs, desc)
            vim.keymap.set("n", lhs, rhs, { buffer = bufnr, desc = desc })
          end
          -- stylua: ignore start
          map("<leader>cre", function() vim.cmd.RustLsp("expandMacro") end, "Expand Macro")
          map("<leader>crc", function() vim.cmd.RustLsp("openCargo") end, "Open Cargo.toml")
          map("<leader>crp", function() vim.cmd.RustLsp("parentModule") end, "Parent Module")
          map("<leader>crr", function() vim.cmd.RustLsp("runnables") end, "Runnables")
          map("<leader>crd", function() vim.cmd.RustLsp("renderDiagnostic") end, "Render Diagnostic")
          map("<leader>crx", function() vim.cmd.RustLsp("explainError") end, "Explain Error")
          map("<leader>crj", function() vim.cmd.RustLsp("joinLines") end, "Join Lines")
          map("<leader>crD", function() vim.cmd.RustLsp("openDocs") end, "Open docs.rs")
          -- stylua: ignore end
        end,
      },
      tools = {
        float_win_config = { border = "rounded" },
      },
    },
  },

  -- Cargo.toml: version completion, upgrade helpers, docs.
  {
    "Saecki/crates.nvim",
    opts = {
      completion = {
        cmp = { enabled = true },
        crates = { enabled = true, max_results = 12 },
      },
    },
    -- stylua: ignore
    keys = {
      { "<leader>cc", "", desc = "+crates", ft = "toml" },
      { "<leader>ccu", function() require("crates").upgrade_all_crates() end, desc = "Upgrade All Crates", ft = "toml" },
      { "<leader>ccU", function() require("crates").update_all_crates() end, desc = "Update All Crates", ft = "toml" },
      { "<leader>ccv", function() require("crates").show_versions_popup() end, desc = "Show Versions", ft = "toml" },
      { "<leader>ccf", function() require("crates").show_features_popup() end, desc = "Show Features", ft = "toml" },
      { "<leader>ccd", function() require("crates").show_dependencies_popup() end, desc = "Show Dependencies", ft = "toml" },
      { "<leader>cco", function() require("crates").open_documentation() end, desc = "Open Documentation", ft = "toml" },
      { "<leader>ccr", function() require("crates").open_repository() end, desc = "Open Repository", ft = "toml" },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "rust", "ron", "toml" } },
  },
}
