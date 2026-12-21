-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
-- Add any additional autocmds here

local augroup = vim.api.nvim_create_augroup("user_config", { clear = true })

-- Quickshell / QML ----------------------------------------------------------

-- :QmllsInit -- seed a Quickshell project with the two config files qmlls reads:
--   .qmlls.ini   stop it hunting for a CMake build dir (Quickshell isn't CMake)
--   .qmllint.ini tune the lint categories that qmlls surfaces as diagnostics
vim.api.nvim_create_user_command("QmllsInit", function()
  local root = vim.fs.root(0, { "shell.qml", ".git" }) or vim.fs.dirname(vim.api.nvim_buf_get_name(0))

  local files = {
    [".qmlls.ini"] = {
      "[General]",
      "no-cmake-calls=true",
      "DisableDefaultImports=false",
      "CMakeJobs=1",
    },
    [".qmllint.ini"] = {
      "[General]",
      "DisableDefaultImports=false",
      "MaxWarnings=-1",
      "",
      "[Warnings]",
      "; Quickshell's PanelWindow/PopupWindow are QML_UNCREATABLE interfaces that it",
      "; instantiates through its own factory, so this check misfires on every window.",
      "UncreatableType=disable",
      "; Quickshell relies on implicit context properties in a lot of idiomatic code.",
      "UnqualifiedAccess=info",
      "UnusedImports=info",
    },
  }

  local written = {}
  for name, lines in pairs(files) do
    local path = root .. "/" .. name
    local fd, err = io.open(path, "w")
    if not fd then
      return vim.notify("Could not write " .. path .. ": " .. tostring(err), vim.log.levels.ERROR, { title = "qmlls" })
    end
    fd:write(table.concat(lines, "\n") .. "\n")
    fd:close()
    table.insert(written, name)
  end

  table.sort(written)
  vim.notify("Wrote " .. table.concat(written, ", ") .. " in " .. root, vim.log.levels.INFO, { title = "qmlls" })
end, { desc = "Write .qmlls.ini + .qmllint.ini for the current QML project" })

-- :Quickshell [config] -- (re)start the bar, replacing any running instance.
vim.api.nvim_create_user_command("Quickshell", function(ev)
  if vim.fn.executable("qs") == 0 then
    return vim.notify("`qs` not found in PATH", vim.log.levels.ERROR, { title = "quickshell" })
  end
  local cmd = { "qs", "-d" }
  if ev.args ~= "" then
    vim.list_extend(cmd, { "-c", ev.args })
  end
  vim.system({ "qs", "kill" }, { text = true }, function()
    vim.system(cmd, { detach = true })
    vim.schedule(function()
      vim.notify("Quickshell restarted", vim.log.levels.INFO, { title = "quickshell" })
    end)
  end)
end, { nargs = "?", desc = "Restart Quickshell" })

-- :QuickshellLog -- follow the running shell's logs in a terminal split.
vim.api.nvim_create_user_command("QuickshellLog", function()
  Snacks.terminal({ "qs", "log", "-f" }, { win = { position = "bottom", height = 0.3 } })
end, { desc = "Follow Quickshell logs" })

-- Treat Quickshell's QML dialect files as qml even with odd extensions.
vim.filetype.add({
  extension = {
    qml = "qml",
    qmldir = "qmldir",
  },
  filename = {
    ["qmldir"] = "qmldir",
    [".qmlls.ini"] = "dosini",
  },
})

-- Misc ----------------------------------------------------------------------

-- Rust/Python projects often ship huge generated files; don't fight them.
vim.api.nvim_create_autocmd("BufReadPre", {
  group = augroup,
  pattern = { "*/target/*", "*/.venv/*", "*/site-packages/*" },
  callback = function(ev)
    vim.bo[ev.buf].readonly = true
  end,
})
