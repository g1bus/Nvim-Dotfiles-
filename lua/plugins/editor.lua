return {
  -- Git diffs / history / merge conflict resolution in real buffers.
  {
    "sindrets/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewClose", "DiffviewFileHistory", "DiffviewToggleFiles" },
    opts = {
      enhanced_diff_hl = true,
      view = {
        merge_tool = { layout = "diff3_mixed" },
      },
    },
    -- stylua: ignore
    keys = {
      { "<leader>gd", "<cmd>DiffviewOpen<cr>", desc = "Diffview Open" },
      { "<leader>gD", "<cmd>DiffviewClose<cr>", desc = "Diffview Close" },
      { "<leader>gh", "<cmd>DiffviewFileHistory %<cr>", desc = "File History" },
      { "<leader>gH", "<cmd>DiffviewFileHistory<cr>", desc = "Branch History" },
    },
  },

  -- Edit a directory like a buffer. Complements the snacks explorer rather than
  -- replacing it -- good for bulk renames in a Rust module tree.
  {
    "stevearc/oil.nvim",
    lazy = false,
    opts = {
      default_file_explorer = false,
      view_options = { show_hidden = true },
      keymaps = {
        ["<C-h>"] = false,
        ["q"] = "actions.close",
      },
    },
    keys = {
      { "<leader>fo", "<cmd>Oil<cr>", desc = "Oil (directory as buffer)" },
      { "-", "<cmd>Oil<cr>", desc = "Open parent directory" },
    },
  },

  -- Persistent undo, visualised.
  {
    "mbbill/undotree",
    cmd = { "UndotreeToggle", "UndotreeShow" },
    keys = {
      { "<leader>uu", "<cmd>UndotreeToggle<cr>", desc = "Undo Tree" },
    },
    init = function()
      vim.g.undotree_WindowLayout = 2
      vim.g.undotree_SetFocusWhenToggle = 1
    end,
  },

  -- Jump between related files / symbols across the whole project.
  {
    "folke/trouble.nvim",
    opts = {
      modes = {
        symbols = {
          desc = "Document Symbols",
          win = { position = "right", size = 0.25 },
        },
      },
    },
  },
}
