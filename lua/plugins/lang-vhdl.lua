-- VHDL.
--
-- LazyVim ships no VHDL extra, so this file plus lua/vhdl/ is the whole stack:
--   * vhdl_ls (rust_hdl, from Mason)  semantic LSP: diagnostics, completion, hover,
--     go-to-definition across files, references, rename, document/workspace symbols.
--     IEEE + std libraries are bundled with the Mason package.
--   * vsg (VHDL Style Guide, from Mason/PyPI)  formatter, run on demand with <leader>cf.
--     Global rules: ~/.config/vsg/vsg.yaml; a project vsg.yaml wins.
--   * tree-sitter-vhdl  highlighting, folds; textobjects from queries/vhdl/textobjects.scm
--     (vaf/vif = process or subprogram, vac/vic = entity/architecture/package,
--      ]f [f ]c [c to jump between them).
--   * snippets/vhdl.json  project templates (FSM, sync, RAM, testbench bits), on top of
--     friendly-snippets' VHDL set; all of them are also in the <leader>vv menu.
--   * lua/vhdl/  simulation (NVC or GHDL -> GTKWave/Surfer), testbench generation,
--     entity instantiation, the action menu. Everything is under <leader>v and :Vhdl.
--
-- vhdl_ls needs to know which files belong to which library. Without a vhdl_ls.toml it
-- only sees the file you have open, so cross-file entities show up as "not declared".
-- <leader>vl writes one that globs the project into one library. The simulator reads
-- the same file, so the LSP and the simulation always agree on the file list.

require("vhdl").setup({
  sim = {
    simulator = "auto", -- nvc if installed, else ghdl
    std = "2008",
    viewer = "auto", -- surfer if installed, else gtkwave
  },
  -- <leader>vg: Claude Code (`claude -p`) writes the testbench, compiles and runs it,
  -- and fixes it until it passes. The rules it follows: ~/.config/nvim/vhdl/testbench-prompt.md;
  -- per-project spec (what the circuit must do): CLAUDE.md in the project root.
  testbench = {
    enabled = true, -- false: plain skeleton only (also <leader>vG)
    model = nil, -- nil = your Claude Code default (opus); "sonnet" is quicker
    effort = "high",
    simulate = true, -- run it through :Vhdl sim when Claude is done
  },
})

-- vhdl_ls reports per-file project status through window/showMessage, which pops up a
-- notification on every file open. These are expected states, not problems.
local quiet = {
  "Library mapping is unknown", -- single file, no vhdl_ls.toml
  "Without library mapping", -- ditto, second half
  "that is not part of the project", -- ditto, third
  "did not match any file", -- a glob in vhdl_ls.toml with no matches (e.g. **/*.vhdl)
}

return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- Mason package `rust_hdl` provides the `vhdl_ls` binary.
        vhdl_ls = {
          root_markers = { "vhdl_ls.toml", ".vhdl_ls.toml", ".git" },
          -- lspconfig requires a vhdl_ls.toml; let a lone .vhd file get single-file
          -- analysis (IEEE/std still resolve) instead of no LSP at all.
          workspace_required = false,
          handlers = {
            ["window/showMessage"] = function(err, result, ctx)
              local msg = result and result.message or ""
              for _, pat in ipairs(quiet) do
                if msg:find(pat, 1, true) then
                  return vim.NIL
                end
              end
              return vim.lsp.handlers["window/showMessage"](err, result, ctx)
            end,
          },
        },
      },
    },
  },

  {
    "mason-org/mason.nvim",
    opts = { ensure_installed = { "rust_hdl", "vsg" } },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "vhdl" } },
  },

  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        vhdl = { "vsg" },
      },
      formatters = {
        -- vsg exits 1 whenever a rule it can't auto-fix is still violated, even though
        -- it did apply every fix it could. Without this conform discards the result.
        vsg = { exit_codes = { 0, 1 } },
      },
    },
  },

  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        -- Mappings are buffer-local, so the group only shows up in VHDL buffers.
        { "<leader>v", group = "vhdl", icon = { icon = "󰍛 ", color = "purple" } },
      },
    },
  },
}
