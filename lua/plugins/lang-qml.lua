-- QML / Quickshell.
--
-- Quickshell configs are plain QML. Everything you need is already on this system:
--   * qmlls  -> /usr/lib/qt6/bin/qmlls  (symlinked to /usr/bin/qmlls6 by qt6-declarative)
--   * Quickshell's own type info -> /usr/lib/qt6/qml/Quickshell/*.qmltypes
-- Because Quickshell installs its QML modules into Qt's default import path, qmlls
-- resolves `import Quickshell`, `Quickshell.Wayland`, `Quickshell.Hyprland`, ... and
-- gives real completion and go-to-definition for them (PanelWindow, WlrLayershell,
-- ScreencopyView, ...). qmlls also runs qmllint internally, so diagnostics come free.
-- Hover text stays empty unless the Qt docs are installed: `pacman -S qt6-doc`, then
-- add `"-d", "/usr/share/doc/qt6"` to the cmd below.

local qt_bin = "/usr/lib/qt6/bin"

---Resolve a Qt tool, preferring the versioned name on $PATH.
---@param name string
---@return string
local function qt_tool(name)
  for _, candidate in ipairs({ name .. "6", qt_bin .. "/" .. name, name }) do
    if vim.fn.executable(candidate) == 1 then
      return candidate
    end
  end
  return name
end

-- Quickshell registers its window types as QML_UNCREATABLE `*Interface` classes and
-- builds the real object at runtime through its own factory. qmlls only sees the
-- static registration, so it flags every `PanelWindow { ... }` -- the single most
-- common thing in a bar config -- as "not creatable". Drop just those, so the
-- uncreatable-type check keeps working for real singletons like `Hyprland`.
local quickshell_pseudo_uncreatable = {
  PanelWindow = true,
  FloatingWindow = true,
  PopupWindow = true,
  QsWindow = true,
}

-- qmlls sends no LSP `code`; it appends the qmllint category to the message,
-- e.g. "Type PanelWindow is not creatable. [uncreatable-type]".
---@param diagnostic table
local function is_quickshell_false_positive(diagnostic)
  local message = tostring(diagnostic.message or "")
  if not message:find("[uncreatable-type]", 1, true) then
    return false
  end
  local type_name = message:match("Type ([%w_]+) is not creatable")
  return type_name ~= nil and quickshell_pseudo_uncreatable[type_name] == true
end

return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        qmlls = {
          -- Use the system qmlls from qt6-declarative, not Mason's build: it has to
          -- match the Qt version Quickshell was compiled against (6.11 here) or the
          -- builtin QtQuick type info won't line up.
          mason = false,
          -- `qmlls` is unversioned only inside the Qt libexec dir on Arch.
          --   -E                use $QML_IMPORT_PATH (set in lua/config/options.lua)
          --   -I                explicit import root, where Quickshell's qmltypes live
          --   --no-cmake-calls  Quickshell configs are not CMake projects; without this
          --                     qmlls hunts for a build dir and spams warnings
          cmd = {
            qt_tool("qmlls"),
            "-E",
            "-I",
            "/usr/lib/qt6/qml",
            "--no-cmake-calls",
          },
          filetypes = { "qml", "qmljs" },
          -- Quickshell configs live at ~/.config/quickshell/<name>/shell.qml and often
          -- are not their own git repo, so anchor on the shell entrypoint first.
          root_markers = {
            { ".qmlls.ini", "shell.qml", "qmldir" },
            ".git",
          },
          handlers = {
            ["textDocument/publishDiagnostics"] = function(err, result, ctx, config)
              if result and result.diagnostics then
                result.diagnostics = vim.tbl_filter(function(d)
                  return not is_quickshell_false_positive(d)
                end, result.diagnostics)
              end
              return vim.lsp.handlers["textDocument/publishDiagnostics"](err, result, ctx, config)
            end,
          },
        },
      },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "qmljs", "javascript" } },
  },

  {
    "stevearc/conform.nvim",
    opts = {
      formatters = {
        qmlformat = {
          command = qt_tool("qmlformat"),
        },
      },
      formatters_by_ft = {
        qml = { "qmlformat" },
      },
    },
  },

  -- Driving Quickshell from inside Neovim. The commands themselves live in
  -- lua/config/autocmds.lua so they exist before any plugin loads.
  -- <leader>q is LazyVim's quit/session prefix, so Quickshell gets <leader>Q.
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>Q", group = "quickshell", icon = "󰍜 " },
      },
    },
  },

  {
    "folke/snacks.nvim",
    -- stylua: ignore
    keys = {
      { "<leader>Qr", "<cmd>Quickshell<cr>", desc = "Restart Quickshell" },
      { "<leader>Ql", "<cmd>QuickshellLog<cr>", desc = "Quickshell Logs" },
      { "<leader>Qi", "<cmd>QmllsInit<cr>", desc = "Write qmlls/qmllint config" },
    },
  },
}
