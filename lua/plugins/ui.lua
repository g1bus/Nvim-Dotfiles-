return {
  -- Markdown rendered in-buffer (docs, README, rustdoc previews, notes).
  {
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown", "norg", "rmd", "org", "codecompanion" },
    dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-mini/mini.icons" },
    opts = {
      code = { sign = false, width = "block", right_pad = 1 },
      heading = { sign = false, icons = {} },
      checkbox = { enabled = true },
    },
    config = function(_, opts)
      require("render-markdown").setup(opts)
      Snacks.toggle({
        name = "Render Markdown",
        get = function()
          return require("render-markdown.state").enabled
        end,
        set = function(enabled)
          local m = require("render-markdown")
          if enabled then
            m.enable()
          else
            m.disable()
          end
        end,
      }):map("<leader>um")
    end,
  },

  -- Nested brackets get distinct colours -- pays off most in QML property trees
  -- and deeply chained Rust iterator expressions.
  {
    "HiPhish/rainbow-delimiters.nvim",
    event = { "BufReadPost", "BufNewFile" },
    config = function()
      local rd = require("rainbow-delimiters")
      vim.g.rainbow_delimiters = {
        strategy = {
          [""] = rd.strategy["global"],
          qml = rd.strategy["local"],
          rust = rd.strategy["local"],
        },
        query = {
          [""] = "rainbow-delimiters",
          lua = "rainbow-blocks",
        },
      }
    end,
  },

  -- Distraction-free editing.
  {
    "folke/zen-mode.nvim",
    cmd = "ZenMode",
    dependencies = { "folke/twilight.nvim", cmd = "Twilight" },
    opts = {
      window = { backdrop = 0.95, width = 120 },
      plugins = {
        gitsigns = { enabled = false },
        twilight = { enabled = true },
      },
    },
    keys = {
      { "<leader>uz", "<cmd>ZenMode<cr>", desc = "Zen Mode" },
    },
  },

  -- Colour codes shown inline -- useful when hand-editing a Quickshell theme.
  {
    "folke/snacks.nvim",
    opts = {
      styles = {
        notification = { wo = { wrap = true } },
      },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "markdown", "markdown_inline", "diff", "vimdoc" } },
  },

  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      -- Surface the active python venv in the statusline.
      if not (opts.sections and opts.sections.lualine_x) then
        return
      end
      table.insert(opts.sections.lualine_x, 1, {
        function()
          local venv = vim.env.VIRTUAL_ENV
          return venv and ("󰌠 " .. vim.fn.fnamemodify(venv, ":t")) or ""
        end,
        cond = function()
          return vim.bo.filetype == "python" and vim.env.VIRTUAL_ENV ~= nil
        end,
      })
    end,
  },
}
