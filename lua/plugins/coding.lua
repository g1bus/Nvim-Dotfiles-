return {
  -- Toggle a node between one line and many. Great for Rust match arms, Python
  -- call signatures and QML property blocks.
  {
    "Wansmer/treesj",
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    cmd = { "TSJToggle", "TSJSplit", "TSJJoin" },
    opts = { use_default_keymaps = false, max_join_length = 150 },
    keys = {
      { "<leader>cj", "<cmd>TSJToggle<cr>", desc = "Split/Join Node" },
    },
  },

  -- Insert print statements that already know the variable under the cursor.
  {
    "andrewferrier/debugprint.nvim",
    opts = {
      keymaps = {
        normal = {
          plain_below = "g?p",
          plain_above = "g?P",
          variable_below = "g?v",
          variable_above = "g?V",
          delete_debug_prints = "g?d",
        },
      },
    },
    dependencies = { "nvim-mini/mini.hipatterns" },
    event = "VeryLazy",
  },

  -- Auto-close and auto-rename tags; QML is bracket-heavy, keep pairs smart.
  {
    "nvim-mini/mini.pairs",
    opts = {
      modes = { insert = true, command = true, terminal = false },
      skip_next = [=[[%w%%%'%[%"%.%`%$]]=],
      skip_ts = { "string" },
      skip_unbalanced = true,
      markdown = true,
    },
  },

  -- Completion: bump the source priority so LSP wins over buffer words, and
  -- enable signature help while typing arguments.
  {
    "saghen/blink.cmp",
    opts = {
      signature = { enabled = true },
      completion = {
        accept = { auto_brackets = { enabled = true } },
        documentation = { auto_show = true, auto_show_delay_ms = 150 },
        ghost_text = { enabled = true },
      },
    },
  },

  -- Note: format-on-save itself is LazyVim's job (<leader>uf toggles it) -- setting
  -- conform's own `format_on_save` makes LazyVim warn and ignore it. Only declare
  -- which formatter runs for which filetype.
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        -- rust-analyzer can format via LSP, but going straight to rustfmt is
        -- faster and keeps working while the server is still indexing.
        rust = { "rustfmt" },
      },
      formatters = {
        rustfmt = { options = { default_edition = "2021" } },
      },
    },
  },
}
