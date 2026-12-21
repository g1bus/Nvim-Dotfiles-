-- Testbenches written by Claude Code (`claude -p`, headless).
--
-- Claude gets the design source, the port-derived skeleton (gen.testbench_lines) and
-- the house rules in ~/.config/nvim/vhdl/testbench-prompt.md. It writes the testbench,
-- then compiles and runs it with the same NVC/GHDL commands as :Vhdl sim (a script in
-- build/claude/) and fixes it until it passes. It may write only the testbench file and
-- run only that script; every other tool call is denied. Runs on your Claude Code
-- login, so no API key is needed. Per-project specs go in the project's CLAUDE.md.
local M = {}

local project = require("vhdl.project")

M.opts = {
  enabled = true, -- false: <leader>vg writes the plain skeleton, as <leader>vG does
  model = nil, ---@type string? nil = your Claude Code default; "sonnet" is quicker
  effort = "high", ---@type string? low|medium|high|xhigh|max (nil = your default)
  prompt = vim.fn.stdpath("config") .. "/vhdl/testbench-prompt.md",
  stop = "10ms", -- stop time for Claude's verification runs; only a safety net
  simulate = true, -- run the finished testbench through :Vhdl sim
  timeout = 900, -- seconds
}

---@type {proc: vim.SystemObj, tb: string, cancelled?: boolean}?
M.job = nil

local NOTIFY_ID = "vhdl_claude_tb"

---@param msg string
---@param level? integer
---@param sticky? boolean keep it up (progress) instead of timing out
local function notify(msg, level, sticky)
  local opts = { title = "vhdl · claude", id = NOTIFY_ID, timeout = sticky and 0 or nil }
  -- vim.notify may go through noice, which drops `id`; replacing in place needs snacks.
  if _G.Snacks and Snacks.notifier then
    Snacks.notifier.notify(msg, level or vim.log.levels.INFO, opts)
  else
    vim.notify(msg, level or vim.log.levels.INFO, opts)
  end
end

function M.available()
  return M.opts.enabled and vim.fn.executable("claude") == 1
end

---@param root string
---@param path string
local function rel(root, path)
  return path:sub(1, #root + 1) == root .. "/" and path:sub(#root + 2) or path
end

---@param secs number
local function clock(secs)
  return ("%d:%02d"):format(secs / 60, secs % 60)
end

---@param a {e: vhdl.Interface, tb: string, tb_path: string, dut_path: string, lib: string, root: string, order: table[], script: string, sim: string, skeleton: string[]}
---@return string
local function build_prompt(a)
  local name = a.e.name
  local archs, deps = {}, {}
  for _, f in ipairs(a.order) do
    for _, u in ipairs(f.units or {}) do
      if u.kind == "architecture" and u.of == name:lower() then
        table.insert(archs, ("`%s` (%s)"):format(u.name, rel(a.root, f.path)))
      end
    end
    if f.path ~= a.dut_path and f.path ~= a.tb_path then
      table.insert(deps, rel(a.root, f.path))
    end
  end

  local rules = project.read(M.opts.prompt)
  if not rules then
    notify("No rules file at " .. M.opts.prompt .. "; going without", vim.log.levels.WARN)
  end

  local P = {
    ("Write a complete self-checking testbench for the VHDL entity `%s` (library `%s`), declared in `%s`."):format(
      name,
      a.lib,
      rel(a.root, a.dut_path)
    ),
    "",
    ("- Create it as `%s` (entity `%s`). Don't touch any other file."):format(rel(a.root, a.tb_path), a.tb),
    ("- Verify it with exactly this command, from the project root (your working directory): `sh %s`"):format(a.script),
    ("  It analyses the design and the testbench, elaborates `%s` and runs it with %s, using the same"):format(
      a.tb,
      a.sim
    ),
    ("  commands as the editor. Its stop time (%s) is only a safety net: a run that reaches it means"):format(
      M.opts.stop
    ),
    "  the testbench never finished on its own.",
    "- Architectures of `" .. name .. "`: " .. (#archs > 0 and table.concat(archs, ", ") or "(none found)") .. ".",
    "- Other files the design depends on: " .. (#deps > 0 and table.concat(deps, ", ") or "none") .. ".",
    "",
    "## Design source: " .. rel(a.root, a.dut_path),
    "",
    "```vhdl",
    vim.trim(project.read(a.dut_path) or ""),
    "```",
    "",
    "## Skeleton generated from the ports",
    "",
    "Start from this; it follows the conventions below. Replace its placeholder comment with real",
    "stimulus and checks.",
    "",
    "```vhdl",
    table.concat(a.skeleton, "\n"),
    "```",
    "",
    rules or "",
  }
  return table.concat(P, "\n")
end

---What a tool call is doing, for the progress notification.
---@param tool string
---@param input table
---@param state {runs: integer}
local function describe(tool, input, state)
  local file = type(input.file_path) == "string" and vim.fs.basename(input.file_path) or ""
  if tool == "Read" then
    return "reading " .. file
  elseif tool == "Write" then
    return "writing " .. file
  elseif tool == "Edit" then
    return "fixing " .. file
  elseif tool == "Bash" then
    state.runs = state.runs + 1
    return state.runs == 1 and "compiling and simulating" or ("re-running the simulation (#%d)"):format(state.runs)
  end
  return "looking around the project"
end

---Ask Claude for a testbench of `e`, written to `tb_path`; on failure the plain
---skeleton is written instead (or a backed-up previous testbench is put back).
---@param a {e: vhdl.Interface, dut_path: string, tb_path: string, root: string, skeleton: string[]}
function M.testbench(a)
  local sim = require("vhdl.sim")
  local simulator = sim.simulator()
  if not simulator then
    return notify("No simulator found (yay -S nvc); Claude needs one to verify", vim.log.levels.ERROR)
  end
  local root, tb_path = a.root, a.tb_path
  local tb = a.e.name .. "_tb"

  -- Claude reads the design from disk.
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(b) == a.dut_path and vim.bo[b].modified then
      vim.api.nvim_buf_call(b, function()
        vim.cmd("silent update")
      end)
    end
  end

  local files = project.files(root)
  local lib = "work"
  for _, f in ipairs(files) do
    if f.path == a.dut_path then
      lib = f.lib
    end
  end
  local order = project.closure(files, lib, a.e.name:lower())
  if #order == 0 then
    -- The design isn't in the project's file list (vhdl_ls.toml): use just its file.
    local info = project.parse_src(project.read(a.dut_path) or "")
    info.path, info.lib = a.dut_path, lib
    order = { info }
  end
  order = vim.list_extend(vim.list_slice(order), { { path = tb_path, lib = lib, units = {} } })

  local dir = root .. "/" .. project.build_dir .. "/claude"
  vim.fn.mkdir(dir, "p")
  local ok, text =
    pcall(sim.script, { top = tb:lower(), lib = lib, root = root, stop = M.opts.stop, order = order }, simulator)
  if not ok then
    return notify("Could not build the verification script: " .. tostring(text), vim.log.levels.ERROR)
  end
  local script = rel(root, dir .. "/" .. tb:lower() .. ".sh")
  vim.fn.writefile(vim.split(text, "\n"), root .. "/" .. script)

  -- An existing testbench is moved aside, so Claude starts clean and a failed run can put it back.
  local backup
  if vim.uv.fs_stat(tb_path) then
    backup = dir .. "/" .. vim.fs.basename(tb_path) .. ".bak"
    vim.uv.fs_rename(tb_path, backup)
  end

  local prompt = build_prompt({
    e = a.e,
    tb = tb,
    tb_path = tb_path,
    dut_path = a.dut_path,
    lib = lib,
    root = root,
    order = order,
    script = script,
    sim = simulator,
    skeleton = a.skeleton,
  })

  local cmd = {
    "claude",
    "-p",
    "--output-format",
    "stream-json",
    "--verbose",
    "--no-session-persistence",
    "--strict-mcp-config", -- no MCP servers: faster start, nothing to call out to
    "--permission-mode",
    "dontAsk", -- anything not allowed below is denied, never prompted
    "--tools",
    "Read,Grep,Glob,Write,Edit,Bash",
    "--allowedTools",
    "Read",
    "Grep",
    "Glob",
    "Write(/" .. tb_path .. ")", -- `//abs/path` is an absolute path in a permission rule
    "Edit(/" .. tb_path .. ")",
    "Bash(sh " .. script .. ")",
  }
  if M.opts.model then
    vim.list_extend(cmd, { "--model", M.opts.model })
  end
  if M.opts.effort then
    vim.list_extend(cmd, { "--effort", M.opts.effort })
  end

  local started = vim.uv.now()
  local state = { runs = 0 }
  local result ---@type table?
  local function progress(what)
    notify(("%s: %s  (%s)"):format(tb, what, clock((vim.uv.now() - started) / 1000)), nil, true)
  end
  local function on_event(ev)
    if ev.type == "assistant" and type(ev.message) == "table" and type(ev.message.content) == "table" then
      for _, c in ipairs(ev.message.content) do
        if c.type == "tool_use" then
          progress(describe(c.name, type(c.input) == "table" and c.input or {}, state))
        end
      end
    elseif ev.type == "result" then
      result = ev
    end
  end

  local pending, stderr = "", {}
  local function on_exit(obj)
    local job = M.job
    M.job = nil
    local okj, last = pcall(vim.json.decode, pending, { luanil = { object = true, array = true } })
    if okj and type(last) == "table" then
      on_event(last)
    end
    local secs = (vim.uv.now() - started) / 1000
    local written = vim.uv.fs_stat(tb_path)
    local reply = result and type(result.result) == "string" and vim.trim(result.result) or ""

    if job and job.cancelled then
      if backup and not written then
        vim.uv.fs_rename(backup, tb_path)
      end
      return notify(tb .. ": cancelled", vim.log.levels.WARN)
    end

    local succeeded = obj.code == 0 and written and not (result and result.is_error)
    if not succeeded then
      local why = reply
      if obj.code == 124 then
        why = ("timed out after %s"):format(clock(M.opts.timeout))
      end
      if result and type(result.permission_denials) == "table" and #result.permission_denials > 0 then
        local d = result.permission_denials[1]
        local input = vim.inspect(d.tool_input or {}, { newline = " ", indent = "" })
        why = why .. ("\ndenied: %s %s"):format(d.tool_name or "?", input:sub(1, 120))
      end
      why = vim.trim(why)
      if why == "" then
        why = vim.trim(table.concat(stderr)):sub(-400)
      end
      local fallback
      if written then
        fallback = "kept what it wrote, but it is unverified"
      elseif backup then
        vim.uv.fs_rename(backup, tb_path)
        fallback = "your previous testbench is back in place"
      else
        vim.fn.writefile(a.skeleton, tb_path)
        fallback = "wrote the plain skeleton instead"
      end
      notify(("%s: Claude failed (%s) -- %s.\n%s"):format(tb, clock(secs), fallback, why), vim.log.levels.ERROR)
    else
      notify(
        ("%s written in %s%s\n\n%s"):format(
          tb,
          clock(secs),
          backup and " (old one: " .. rel(root, backup) .. ")" or "",
          reply
        )
      )
    end

    -- Show it (a buffer already holding the file is reloaded), unless mid-typing elsewhere.
    vim.cmd.checktime()
    if vim.api.nvim_get_mode().mode == "n" then
      vim.cmd.edit(vim.fn.fnameescape(tb_path))
    end

    if M.opts.simulate and succeeded then
      local in_project = false
      for _, f in ipairs(project.files(root)) do
        in_project = in_project or f.path == tb_path
      end
      -- Outside the vhdl_ls.toml file list, the closure can't find it: pin the file order.
      sim.start({ top = tb:lower(), lib = lib, root = root, order = not in_project and order or nil })
    end
  end

  local okp, proc = pcall(vim.system, cmd, {
    cwd = root,
    stdin = prompt,
    timeout = M.opts.timeout * 1000,
    stdout = function(_, data)
      if not data then
        return
      end
      pending = pending .. data
      while true do
        local nl = pending:find("\n", 1, true)
        if not nl then
          break
        end
        local line = pending:sub(1, nl - 1)
        pending = pending:sub(nl + 1)
        vim.schedule(function()
          local okj, ev = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
          if okj and type(ev) == "table" then
            on_event(ev)
          end
        end)
      end
    end,
    stderr = function(_, data)
      if data then
        table.insert(stderr, data)
      end
    end,
  }, function(obj)
    vim.schedule(function()
      on_exit(obj)
    end)
  end)
  if not okp then
    if backup then
      vim.uv.fs_rename(backup, tb_path)
    end
    return notify("Could not start claude: " .. tostring(proc), vim.log.levels.ERROR)
  end
  M.job = { proc = proc, tb = tb }
  progress("starting (" .. (M.opts.model or "default model") .. ")")
end

function M.cancel()
  if not M.job then
    return notify("No testbench generation running")
  end
  M.job.cancelled = true
  M.job.proc:kill(15)
end

return M
