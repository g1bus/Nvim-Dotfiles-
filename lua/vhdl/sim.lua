-- Simulation, QuestaSim-style, on open-source tools.
--
--   Questa            here
--   vcom (all files)  :Vhdl compile          analyse the whole project in dependency order
--   vsim + run -all   :Vhdl sim [top] [T]    analyse -> elaborate -> run, dump waves
--   restart / run     :Vhdl rerun            same top, same stop time / generics
--   wave window       :Vhdl wave             GTKWave or Surfer on the dump; a saved
--                                            waves/<top>.gtkw layout is reloaded (≈ wave.do)
--   transcript        overseer output dock   errors/asserts become diagnostics + quickfix
--   coverage          :Vhdl coverage         NVC statement/branch/toggle -> HTML report
--
-- Simulators: NVC (preferred: fast, good VHDL-2008/2019, FST waves, coverage) or GHDL.
-- Everything runs from the project root and writes to build/<simulator>/.
local M = {}

local project = require("vhdl.project")

---@class vhdl.SimOpts
M.opts = {
  simulator = "auto", ---@type "auto"|"nvc"|"ghdl"
  std = "2008", ---@type "1993"|"2002"|"2008"|"2019"
  viewer = "auto", ---@type "auto"|"surfer"|"gtkwave"
  relaxed = true, -- ghdl -frelaxed / nvc --relaxed: accept common vendor-code sloppiness
  exit_severity = "error", -- assertion severity that fails the run
  nvc = { analyse = {}, elab = {}, run = {} }, -- extra flags per phase
  ghdl = { analyse = {}, run = {} },
}

---@class vhdl.Run
---@field top string
---@field lib string
---@field root string
---@field stop? string
---@field generics? string[] "NAME=VALUE"
---@field cover? boolean
---@field compile_only? boolean
---@field order? {path:string, lib:string}[] files to analyse, in order (default: top's closure)

M.last = nil ---@type vhdl.Run?
M.watching = false
local viewers = {} ---@type table<string, vim.SystemObj> wave path -> viewer process

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "vhdl" })
end

---@return "nvc"|"ghdl"|nil
function M.simulator()
  local s = M.opts.simulator
  if s ~= "auto" then
    return vim.fn.executable(s) == 1 and s or nil
  end
  for _, c in ipairs({ "nvc", "ghdl" }) do
    if vim.fn.executable(c) == 1 then
      return c
    end
  end
end

local function sh(list)
  return table.concat(vim.tbl_map(vim.fn.shellescape, list), " ")
end

---Path as seen from the root (shorter output, clickable diagnostics).
local function rel(root, path)
  if path:sub(1, #root + 1) == root .. "/" then
    return path:sub(#root + 2)
  end
  return path
end

---Consecutive runs of files in the same library -> one analyse command each.
---@param order vhdl.FileInfo[]
local function groups(order)
  local out = {}
  for _, f in ipairs(order) do
    local last = out[#out]
    if last and last.lib == f.lib then
      table.insert(last.files, f.path)
    else
      table.insert(out, { lib = f.lib, files = { f.path } })
    end
  end
  return out
end

---Shell script for one run.
---@param run vhdl.Run
---@param sim "nvc"|"ghdl"
---@return string script, string? wave
local function script(run, sim)
  local root = run.root
  local files = project.files(root)
  local order = run.order
    or (run.compile_only and project.compile_order(files) or project.closure(files, run.lib, run.top))
  if #order == 0 then
    error(
      run.compile_only and ("no VHDL files under " .. root) or ("entity %s not found in the project"):format(run.top)
    )
  end
  local dir = project.build_dir .. "/" .. sim
  local lines = { "set -e", "mkdir -p " .. sh({ dir }) }
  local wave

  if sim == "nvc" then
    local global = { "nvc", "--std=" .. M.opts.std, "--messages=compact", "-L", dir }
    local function work(lib)
      lib = lib:lower()
      return "--work=" .. lib .. ":" .. dir .. "/" .. lib
    end
    for _, g in ipairs(groups(order)) do
      local cmd = vim.list_extend(vim.list_extend({}, global), { work(g.lib), "-a" })
      if M.opts.relaxed then
        table.insert(cmd, "--relaxed")
      end
      vim.list_extend(cmd, M.opts.nvc.analyse)
      for _, f in ipairs(g.files) do
        table.insert(cmd, rel(root, f))
      end
      table.insert(lines, sh(cmd))
    end
    if not run.compile_only then
      local cmd = vim.list_extend(vim.list_extend({}, global), { work(run.lib), "-e" })
      vim.list_extend(cmd, M.opts.nvc.elab)
      for _, g in ipairs(run.generics or {}) do
        vim.list_extend(cmd, { "-g", g })
      end
      if run.cover then
        vim.list_extend(cmd, { "--cover=statement,branch,toggle", "--cover-file=" .. dir .. "/" .. run.top .. ".ncdb" })
      end
      wave = dir .. "/" .. run.top .. ".fst"
      vim.list_extend(cmd, { run.top, "-r", "--wave=" .. wave, "--exit-severity=" .. M.opts.exit_severity })
      if run.stop and run.stop ~= "" then
        table.insert(cmd, "--stop-time=" .. run.stop)
      end
      vim.list_extend(cmd, M.opts.nvc.run)
      if run.cover then
        -- Report coverage even when an assertion fails; keep the run's exit status.
        local report = dir .. "/coverage_" .. run.top
        table.insert(lines, "rc=0; " .. sh(cmd) .. " || rc=$?")
        table.insert(
          lines,
          sh({ "nvc", work(run.lib), "--cover-report", "-o", report, dir .. "/" .. run.top .. ".ncdb" })
        )
        table.insert(lines, "echo " .. sh({ "coverage report: " .. report .. "/index.html" }))
        table.insert(lines, "[ $rc -eq 0 ] || exit $rc")
      else
        table.insert(lines, sh(cmd))
      end
    end
  else -- ghdl
    local std = ({ ["1987"] = "87", ["1993"] = "93", ["2002"] = "02", ["2008"] = "08", ["2019"] = "19" })[M.opts.std]
    local function base(lib)
      local b = { "--std=" .. (std or "08"), "--workdir=" .. dir, "--work=" .. lib:lower(), "-P" .. dir }
      if M.opts.relaxed then
        table.insert(b, "-frelaxed")
      end
      return b
    end
    for _, g in ipairs(groups(order)) do
      local cmd = vim.list_extend({ "ghdl", "-a" }, base(g.lib))
      vim.list_extend(cmd, M.opts.ghdl.analyse)
      for _, f in ipairs(g.files) do
        table.insert(cmd, rel(root, f))
      end
      table.insert(lines, sh(cmd))
    end
    if not run.compile_only then
      table.insert(lines, sh(vim.list_extend(vim.list_extend({ "ghdl", "-e" }, base(run.lib)), { run.top })))
      wave = dir .. "/" .. run.top .. ".ghw"
      local cmd = vim.list_extend(vim.list_extend({ "ghdl", "-r" }, base(run.lib)), {
        run.top,
        "--wave=" .. wave,
        "--assert-level=" .. M.opts.exit_severity, -- GHDL otherwise exits 0 on failed asserts
      })
      if run.stop and run.stop ~= "" then
        table.insert(cmd, "--stop-time=" .. run.stop)
      end
      for _, g in ipairs(run.generics or {}) do
        table.insert(cmd, "-g" .. g)
      end
      vim.list_extend(cmd, M.opts.ghdl.run)
      table.insert(lines, sh(cmd))
    end
  end
  if wave then
    table.insert(lines, "echo; echo " .. sh({ "waveform: " .. wave }))
  end
  return table.concat(lines, "\n"), wave and (root .. "/" .. wave)
end
M.script = script

local severities = {
  error = "E",
  failure = "E",
  fatal = "E",
  warning = "W",
  note = "I",
  info = "I",
}

---One line of NVC (--messages=compact) or GHDL output -> quickfix item.
---  nvc:  src/a.vhd:33:24: error: unexpected ;
---        tb/t.vhd:28:12: error: 115ns+1: q should be 0 on wrap
---  ghdl: src/a.vhd:33:24:error: primary expression expected
---        tb/t.vhd:28:5:@115ns:(assertion error): q should be 0 on wrap
---@param line string
function M.parse_line(line)
  line = line:gsub("\27%[[%d;]*[mK]", ""):gsub("\r", "")
  local file, lnum, col, rest = line:match("^([^%s:][^:]*):(%d+):(%d+):%s*(.*)$")
  if not file then
    return nil
  end
  local sev, msg = rest:match("^(%a+):%s*(.*)$")
  if not sev then
    local at, kind, m = rest:match("^(@[^:]*):%(([%a ]+)%):%s*(.*)$")
    if at then
      sev, msg = kind:match("(%a+)$"), at .. " " .. m
    end
  end
  local t = sev and severities[sev:lower()]
  if not t then
    return nil
  end
  return { filename = file, lnum = tonumber(lnum), col = tonumber(col), type = t, text = msg }
end

---Start (or restart) a run in an overseer task.
---@param run vhdl.Run
function M.start(run)
  local sim = M.simulator()
  if not sim then
    return notify("No simulator found. Install NVC (yay -S nvc) or GHDL; see :Vhdl info", vim.log.levels.ERROR)
  end
  local ok, text, wave = pcall(script, run, sim)
  if not ok then
    return notify(tostring(text), vim.log.levels.ERROR)
  end
  M.last = run
  local overseer = require("overseer")
  local what = run.compile_only and "compile" or (run.cover and "coverage" or "sim")
  local task = overseer.new_task({
    name = ("vhdl %s%s (%s)"):format(what, run.compile_only and "" or (" " .. run.top), sim),
    cmd = { "sh", "-c", text },
    cwd = run.root,
    components = {
      { "on_output_parse", parser = M.parse_line },
      { "on_result_diagnostics", remove_on_restart = true },
      { "on_result_diagnostics_quickfix", set_empty_results = true },
      { "open_output", direction = "dock", on_start = "always", focus = false },
      "on_exit_set_status",
      { "unique", replace = true },
    },
    metadata = { vhdl = run },
  })
  task:subscribe("on_complete", function(_, status, result)
    if status == "CANCELED" then
      return -- replaced by a newer run, or stopped by hand
    end
    local errors = 0
    for _, d in ipairs(result and result.diagnostics or {}) do
      if d.type == "E" then
        errors = errors + 1
      end
    end
    vim.schedule(function()
      if run.cover then
        local report = ("%s/%s/%s/coverage_%s/index.html"):format(run.root, project.build_dir, sim, run.top)
        if vim.uv.fs_stat(report) then
          vim.ui.open(report)
        end
      end
      if status == "SUCCESS" then
        local msg = run.compile_only and "Compiled OK" or ("%s finished"):format(run.top)
        if wave and viewers[wave] and not viewers[wave]:is_closing() then
          msg = msg .. " -- reload the waveform in the viewer"
        end
        notify(msg)
      else
        local what = run.compile_only and "Compile" or run.top
        if errors > 0 then
          notify(
            ("%s failed: %d error(s). <leader>xq for the list, ]q / [q to jump"):format(what, errors),
            vim.log.levels.ERROR
          )
        else
          notify(what .. " failed -- see the output (<leader>vo)", vim.log.levels.ERROR)
        end
      end
    end)
    -- Stay subscribed: restarting the task from the overseer list reports again.
  end)
  task:start()
end

---Entity to simulate for the current buffer:
---  a testbench -> itself; a design entity -> the testbench(es) that instantiate it.
---@param cb fun(ent: vhdl.Entity)
function M.resolve_top(cb)
  local root = project.root()
  local src = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  local here = project.parse_src(src).entities[1]
  local ents = project.entities(root)
  local path = vim.api.nvim_buf_get_name(0)

  if here then
    for _, e in ipairs(ents) do
      if e.name == here.name and e.path == path then
        if e.is_tb then
          return cb(e)
        end
        local tbs = project.testbenches_for(root, e.name)
        if #tbs == 1 then
          return cb(tbs[1])
        elseif #tbs > 1 then
          return M.pick_tb(cb, tbs)
        end
        return notify(
          ("No testbench instantiates %s. Generate one with <leader>vg, or pick a top with <leader>vt"):format(e.name),
          vim.log.levels.WARN
        )
      end
    end
    if not here.has_ports then
      -- Not part of the project glob (e.g. unsaved new file): still try it.
      return cb({ name = here.name, lib = "work", path = path, is_tb = true })
    end
  end
  M.pick_tb(cb)
end

---@param cb fun(ent: vhdl.Entity)
---@param list? vhdl.Entity[]
function M.pick_tb(cb, list)
  list = list or vim.tbl_filter(function(e)
    return e.is_tb
  end, project.entities(project.root()))
  if #list == 0 then
    return notify("No testbenches found (entities without ports, or named *_tb)", vim.log.levels.WARN)
  end
  vim.ui.select(list, {
    prompt = "Simulate",
    format_item = function(e)
      return ("%s  (%s)"):format(e.name, vim.fn.fnamemodify(e.path, ":~:."))
    end,
  }, function(e)
    if e then
      cb(e)
    end
  end)
end

---@param ent vhdl.Entity
---@param extra? {stop?:string, generics?:string[], cover?:boolean}
local function run_entity(ent, extra)
  extra = extra or {}
  M.start({
    top = ent.name,
    lib = ent.lib,
    root = project.root(),
    stop = extra.stop,
    generics = extra.generics,
    cover = extra.cover,
  })
end

function M.sim_current()
  M.resolve_top(run_entity)
end

function M.sim_pick()
  M.pick_tb(run_entity)
end

---Prompt for stop time and generic overrides (remembered for :Vhdl rerun).
function M.sim_with_options()
  M.resolve_top(function(ent)
    local prev = (M.last and M.last.top == ent.name) and M.last or {}
    vim.ui.input(
      { prompt = "Stop time (e.g. 10us; blank = run until done): ", default = prev.stop or "" },
      function(stop)
        if stop == nil then
          return
        end
        vim.ui.input({
          prompt = "Top-level (testbench) generics NAME=VALUE ... (blank = defaults): ",
          default = table.concat(prev.generics or {}, " "),
        }, function(g)
          if g == nil then
            return
          end
          run_entity(ent, { stop = stop, generics = vim.split(g, "%s+", { trimempty = true }) })
        end)
      end
    )
  end)
end

function M.coverage()
  if M.simulator() ~= "nvc" then
    return notify("Coverage needs NVC (yay -S nvc)", vim.log.levels.WARN)
  end
  M.resolve_top(function(ent)
    run_entity(ent, { cover = true })
  end)
end

function M.compile()
  M.start({ top = "", lib = "work", root = project.root(), compile_only = true })
end

function M.rerun()
  if not M.last then
    return M.sim_current()
  end
  M.start(M.last)
end

---Re-run the last simulation whenever a VHDL file in the project is written.
function M.toggle_watch()
  M.watching = not M.watching
  local group = vim.api.nvim_create_augroup("vhdl_watch", { clear = true })
  if M.watching then
    vim.api.nvim_create_autocmd("BufWritePost", {
      group = group,
      pattern = { "*.vhd", "*.vhdl" },
      callback = function()
        if M.last then
          M.start(M.last)
        end
      end,
    })
    if not M.last then
      M.sim_current()
    end
  end
  notify("Watch mode " .. (M.watching and "on: re-simulating on every save" or "off"))
end

---Open the waveform of `top` (default: last run) in Surfer or GTKWave.
---@param top? string
function M.wave(top)
  local root = M.last and M.last.root or project.root()
  top = top or (M.last and not M.last.compile_only and M.last.top) or nil
  local candidates = {}
  for _, sim in ipairs({ "nvc", "ghdl" }) do
    local dir = ("%s/%s/%s"):format(root, project.build_dir, sim)
    if top then
      for _, ext in ipairs({ "fst", "ghw", "vcd" }) do
        table.insert(candidates, ("%s/%s.%s"):format(dir, top, ext))
      end
    else
      vim.list_extend(candidates, vim.fn.glob(dir .. "/*.{fst,ghw,vcd}", true, true))
    end
  end
  candidates = vim.tbl_filter(function(p)
    return vim.uv.fs_stat(p) ~= nil
  end, candidates)
  table.sort(candidates, function(a, b)
    return vim.uv.fs_stat(a).mtime.sec > vim.uv.fs_stat(b).mtime.sec
  end)
  local wave = candidates[1]
  if not wave then
    return notify("No waveform yet -- simulate first (<leader>vs)", vim.log.levels.WARN)
  end
  if viewers[wave] and not viewers[wave]:is_closing() then
    return notify("Viewer already open for " .. vim.fn.fnamemodify(wave, ":t") .. " -- reload it there")
  end

  local viewer = M.opts.viewer
  if viewer == "auto" then
    viewer = vim.fn.executable("surfer") == 1 and "surfer" or "gtkwave"
  end
  if vim.fn.executable(viewer) == 0 then
    return notify("No waveform viewer: pacman -S gtkwave (or install Surfer)", vim.log.levels.ERROR)
  end
  local cmd = { viewer, wave }
  if viewer == "gtkwave" then
    -- A saved signal layout, like Questa's wave.do. Save one from GTKWave with
    -- File > Write Save File to waves/<top>.gtkw and it is reused from then on.
    local name = vim.fn.fnamemodify(wave, ":t:r")
    for _, p in ipairs({ root .. "/waves/" .. name .. ".gtkw", root .. "/" .. name .. ".gtkw" }) do
      if vim.uv.fs_stat(p) then
        table.insert(cmd, p)
        break
      end
    end
  end
  local ok, proc = pcall(vim.system, cmd, { cwd = root, detach = true })
  if not ok then
    return notify("Could not start " .. viewer .. ": " .. tostring(proc), vim.log.levels.ERROR)
  end
  viewers[wave] = proc
end

---Run VUnit's run.py (if the project has one) with the detected simulator.
---@param args? string[]
function M.vunit(args)
  local root = project.root()
  local runpy = vim.fs.find("run.py", { path = root, limit = 1 })[1]
  if not runpy then
    return notify("No run.py under " .. root, vim.log.levels.WARN)
  end
  local sim = M.simulator()
  local cmd = vim.list_extend({ "python3", rel(root, runpy) }, args or {})
  require("overseer")
    .new_task({
      name = "vunit " .. table.concat(args or {}, " "),
      cmd = cmd,
      cwd = root,
      env = sim and { VUNIT_SIMULATOR = sim } or nil,
      components = {
        { "on_output_parse", parser = M.parse_line },
        { "on_result_diagnostics", remove_on_restart = true },
        { "on_result_diagnostics_quickfix", set_empty_results = true },
        { "open_output", direction = "dock", on_start = "always", focus = false },
        "on_exit_set_status",
        "on_complete_notify",
        { "unique", replace = true },
      },
    })
    :start()
end

---Compile a verification library into ~/.nvc/lib with `nvc --install`.
---@param pkg string osvvm | uvvm | vunit | ...
function M.install(pkg)
  if vim.fn.executable("nvc") == 0 then
    return notify("`:Vhdl install` needs NVC", vim.log.levels.ERROR)
  end
  require("overseer")
    .new_task({
      name = "nvc --install " .. pkg,
      cmd = { "nvc", "--std=" .. M.opts.std, "--install", pkg },
      components = { { "open_output", direction = "dock", on_start = "always" }, "default" },
    })
    :start()
end

return M
