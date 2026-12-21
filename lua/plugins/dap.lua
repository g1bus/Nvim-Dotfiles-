-- Debugging. `lazyvim.plugins.extras.dap.core` brings nvim-dap + dap-ui + mason-nvim-dap.
-- Rust goes through rustaceanvim's codelldb wiring (<leader>dr for debuggables);
-- Python goes through nvim-dap-python + debugpy (<leader>dPt / <leader>dPc).
return {
  {
    "theHamsta/nvim-dap-virtual-text",
    dependencies = { "mfussenegger/nvim-dap" },
    opts = {
      enabled = true,
      commented = true,
      virt_text_pos = "eol",
      all_frames = false,
    },
  },

  {
    "mfussenegger/nvim-dap",
    opts = function()
      local dap = require("dap")

      -- codelldb comes from Mason (see lua/plugins/lsp.lua ensure_installed).
      -- rustaceanvim configures its own adapter; this one covers plain C/C++/Zig
      -- binaries and lets you attach to an arbitrary Rust executable by path.
      if not dap.adapters.codelldb then
        dap.adapters.codelldb = {
          type = "server",
          port = "${port}",
          executable = {
            command = vim.fn.exepath("codelldb"),
            args = { "--port", "${port}" },
          },
        }
      end

      dap.configurations.rust = dap.configurations.rust or {}
      table.insert(dap.configurations.rust, {
        name = "Launch binary (prompt for path)",
        type = "codelldb",
        request = "launch",
        program = function()
          return vim.fn.input("Path to executable: ", vim.uv.cwd() .. "/target/debug/", "file")
        end,
        cwd = "${workspaceFolder}",
        stopOnEntry = false,
      })
    end,
  },
}
