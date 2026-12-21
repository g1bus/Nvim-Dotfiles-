-- VHDL workbench: :Vhdl command, buffer settings and <leader>v keymaps.
-- Plugin specs (LSP, formatter, treesitter) live in lua/plugins/lang-vhdl.lua.
local M = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "vhdl" })
end

---Write a vhdl_ls.toml (or open the existing one).
function M.lsinit()
  local project = require("vhdl.project")
  local root = project.root()
  for _, name in ipairs({ "vhdl_ls.toml", ".vhdl_ls.toml" }) do
    if vim.uv.fs_stat(root .. "/" .. name) then
      return vim.cmd.edit(vim.fn.fnameescape(root .. "/" .. name))
    end
  end
  -- Only list extensions that exist: vhdl_ls warns about every glob that
  -- matches nothing, on every start.
  local globs = {}
  for _, ext in ipairs({ "vhd", "vhdl" }) do
    if #vim.fn.glob(root .. "/**/*." .. ext, true, true) > 0 then
      table.insert(globs, ('"**/*.%s"'):format(ext))
    end
  end
  if #globs == 0 then
    globs = { '"**/*.vhd"' }
  end
  local path = root .. "/vhdl_ls.toml"
  vim.fn.writefile({
    "# vhdl_ls project file -- https://github.com/VHDL-LS/rust_hdl#configuration",
    "# Also read by :Vhdl sim/compile, so libraries here are what gets simulated.",
    "# Paths are relative to this file; globs are allowed. Add more libraries as",
    "# `[libraries.<name>]` tables; vendor code (e.g. unisim) gets is_third_party = true.",
    "# The library can't be called `work`; `use work.x` still resolves to this one.",
    "",
    "[libraries]",
    ("defaultlib.files = [%s]"):format(table.concat(globs, ", ")),
    "",
    "[lint]",
    "unused = 'warning'",
    "unnecessary_work_library = false",
  }, path)
  notify("Wrote " .. path .. "; restarting vhdl_ls")
  pcall(vim.cmd, "lsp restart vhdl_ls")
  vim.cmd.edit(vim.fn.fnameescape(path))
end

---Toolchain status, with install hints for whatever is missing.
function M.info()
  local sim = require("vhdl.sim")
  local project = require("vhdl.project")
  local function ver(bin, args)
    if vim.fn.executable(bin) == 0 then
      return nil
    end
    local r = vim.system(vim.list_extend({ bin }, args or { "--version" }), { text = true }):wait(3000)
    return vim.split(vim.trim((r.stdout or "") .. (r.stderr or "")), "\n")[1]
  end
  local rows = {
    { "vhdl_ls (LSP)", ver("vhdl_ls"), ":MasonInstall rust_hdl" },
    { "vsg (formatter)", ver("vsg"), ":MasonInstall vsg" },
    { "nvc (simulator)", ver("nvc"), "yay -S nvc" },
    { "ghdl (simulator)", ver("ghdl"), "optional, NVC is preferred" },
    { "gtkwave (waves)", ver("gtkwave") and "installed", "sudo pacman -S gtkwave" },
    { "surfer (waves)", ver("surfer"), "optional; yay -S surfer-waveform-git-bin" },
  }
  local lines = { "# VHDL toolchain", "" }
  for _, r in ipairs(rows) do
    table.insert(lines, ("- %-18s %s"):format(r[1], r[2] and ("✓ " .. r[2]) or ("✗ missing -- " .. r[3])))
  end
  local root = project.root()
  local files = project.files(root)
  vim.list_extend(lines, {
    "",
    "Simulator in use: " .. (sim.simulator() or "none"),
    "Project root: " .. root,
    ("Files: %d in %d librar(y/ies)"):format(#files, #project.libraries(root)),
  })
  vim.lsp.util.open_floating_preview(
    lines,
    "markdown",
    { border = "rounded", title = " vhdl ", focus_id = "vhdl_info" }
  )
end

local subcommands = {
  sim = function(args)
    local sim = require("vhdl.sim")
    if not args[1] then
      return sim.sim_current()
    end
    local lib = "work"
    for _, e in ipairs(require("vhdl.project").entities(require("vhdl.project").root())) do
      if e.name == args[1]:lower() then
        lib = e.lib
      end
    end
    local generics = vim.list_slice(args, 3)
    sim.start({
      top = args[1]:lower(),
      lib = lib,
      root = require("vhdl.project").root(),
      stop = args[2],
      generics = generics,
    })
  end,
  rerun = function()
    require("vhdl.sim").rerun()
  end,
  pick = function()
    require("vhdl.sim").sim_pick()
  end,
  compile = function()
    require("vhdl.sim").compile()
  end,
  coverage = function()
    require("vhdl.sim").coverage()
  end,
  watch = function()
    require("vhdl.sim").toggle_watch()
  end,
  wave = function(args)
    require("vhdl.sim").wave(args[1])
  end,
  vunit = function(args)
    require("vhdl.sim").vunit(args)
  end,
  install = function(args)
    require("vhdl.sim").install(args[1] or "osvvm")
  end,
  tb = function(args)
    if args[1] == "cancel" then
      return require("vhdl.claude").cancel()
    end
    require("vhdl.gen").testbench(args[1] == "plain")
  end,
  instantiate = function()
    require("vhdl.gen").instantiate()
  end,
  component = function()
    require("vhdl.gen").insert_component()
  end,
  signals = function()
    require("vhdl.gen").insert_signals()
  end,
  lsinit = M.lsinit,
  info = M.info,
  menu = function()
    require("vhdl.menu").open()
  end,
}

---@param buf integer
local function on_vhdl_buffer(buf)
  local o = vim.bo[buf]
  o.shiftwidth = 2
  o.tabstop = 2
  o.softtabstop = 2
  o.expandtab = true
  o.commentstring = "-- %s"
  -- Ports and signals love long names; a ruler at 100 helps line up port maps.
  -- (setlocal on a window option sticks to this buffer in this window.)
  vim.opt_local.colorcolumn = "100"
  -- vsg rewrites whole files and takes ~1s; keep it on <leader>cf, not on every save.
  vim.b[buf].autoformat = false

  local function map(lhs, rhs, desc, mode)
    vim.keymap.set(mode or "n", lhs, rhs, { buffer = buf, desc = desc, silent = true })
  end
  local sim = function(fn)
    return function(...)
      require("vhdl.sim")[fn](...)
    end
  end
  local gen = function(fn)
    return function()
      require("vhdl.gen")[fn]()
    end
  end

  map("<leader>vv", function()
    require("vhdl.menu").open()
  end, "Actions Menu")
  map("<leader>vs", sim("sim_current"), "Simulate")
  map("<leader>vS", sim("sim_with_options"), "Simulate with Options")
  map("<leader>vt", sim("sim_pick"), "Simulate: Pick Testbench")
  map("<leader>vr", sim("rerun"), "Re-run Last")
  map("<leader>vW", sim("toggle_watch"), "Toggle Watch (sim on save)")
  map("<leader>vw", function()
    require("vhdl.sim").wave()
  end, "Open Waveform")
  map("<leader>vc", sim("compile"), "Compile Project")
  map("<leader>vC", sim("coverage"), "Coverage Report")
  map("<leader>vo", function()
    require("overseer").toggle()
  end, "Toggle Sim Output")
  map("<leader>vg", gen("testbench"), "Generate Testbench (Claude)")
  map("<leader>vG", function()
    require("vhdl.gen").testbench(true)
  end, "Generate Testbench Skeleton")
  map("<leader>vi", gen("instantiate"), "Instantiate Entity")
  map("<leader>vk", gen("insert_component"), "Insert Component")
  map("<leader>vd", gen("insert_signals"), "Declare Entity Signals")
  map("<leader>vl", M.lsinit, "vhdl_ls.toml")
  map("<leader>vR", "<cmd>lsp restart vhdl_ls<cr>", "Restart vhdl_ls")
  map("<leader>v?", M.info, "Toolchain Status")

  -- The three assignment operators, without reaching for shifted keys.
  map("<M-,>", " <= ", "Signal assign  <=", "i")
  map("<M-.>", " => ", "Association  =>", "i")
  map("<M-;>", " := ", "Variable assign  :=", "i")
end

---@param opts? {sim?: vhdl.SimOpts, testbench?: table}
function M.setup(opts)
  opts = opts or {}
  local sim = require("vhdl.sim")
  sim.opts = vim.tbl_deep_extend("force", sim.opts, opts.sim or {})
  local claude = require("vhdl.claude")
  claude.opts = vim.tbl_deep_extend("force", claude.opts, opts.testbench or {})

  vim.api.nvim_create_user_command("Vhdl", function(ev)
    local sub = ev.fargs[1] or "menu"
    local fn = subcommands[sub]
    if not fn then
      return notify("Unknown subcommand: " .. sub, vim.log.levels.ERROR)
    end
    fn(vim.list_slice(ev.fargs, 2))
  end, {
    nargs = "*",
    desc = "VHDL: sim [top] [stop] [G=V..] | rerun | pick | compile | coverage | watch | wave | tb | instantiate | ...",
    complete = function(arg, line)
      local words = vim.split(line, "%s+")
      if #words <= 2 then
        return vim.tbl_filter(function(s)
          return s:find(arg, 1, true) == 1
        end, vim.tbl_keys(subcommands))
      end
      if words[2] == "sim" or words[2] == "wave" then
        local names = {}
        for _, e in ipairs(require("vhdl.project").entities(require("vhdl.project").root())) do
          if e.is_tb then
            table.insert(names, e.name)
          end
        end
        return names
      elseif words[2] == "install" then
        return { "osvvm", "uvvm", "vunit", "xpm", "vivado", "quartus" }
      elseif words[2] == "tb" then
        return { "plain", "cancel" }
      end
      return {}
    end,
  })

  local group = vim.api.nvim_create_augroup("user_vhdl", { clear = true })

  -- Without vhdl_ls.toml the LSP analyses each file alone, so every `use work.x` and
  -- `entity work.y` is flagged "not declared" -- while the simulation works fine.
  -- Say so once per project instead of leaving a screen of false errors unexplained.
  local hinted = {}
  vim.api.nvim_create_autocmd("LspAttach", {
    group = group,
    callback = function(ev)
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if not client or client.name ~= "vhdl_ls" then
        return
      end
      local project = require("vhdl.project")
      local root = project.root(ev.buf)
      if hinted[root] or vim.uv.fs_stat(root .. "/vhdl_ls.toml") or vim.uv.fs_stat(root .. "/.vhdl_ls.toml") then
        return
      end
      hinted[root] = true
      if #project.files(root) > 1 then
        notify(
          "No vhdl_ls.toml here, so names from other files show as undeclared.\nPress <leader>vl to create one.",
          vim.log.levels.WARN
        )
      end
    end,
  })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "vhdl",
    callback = function(ev)
      on_vhdl_buffer(ev.buf)
    end,
  })
end

return M
