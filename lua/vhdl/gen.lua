-- Code generators: instance, signals, component, testbench.
local M = {}

local project = require("vhdl.project")
local entity = require("vhdl.entity")

local function indent_unit(buf)
  return string.rep(" ", vim.bo[buf or 0].shiftwidth > 0 and vim.bo[buf or 0].shiftwidth or 2)
end

local function maxlen(items, key)
  local n = 0
  for _, it in ipairs(items) do
    n = math.max(n, #it[key])
  end
  return n
end

local function pad(s, n)
  return s .. string.rep(" ", n - #s)
end

---A sensible initial value so a testbench signal isn't 'U' at t=0.
---@param p vhdl.Port
---@return string?
local function zero(p)
  local t = p.type:lower()
  if t:match("^std_u?logic$") or t == "bit" then
    return "'0'"
  elseif
    t:match("^std_u?logic_vector")
    or t:match("^unsigned")
    or t:match("^signed")
    or t:match("^bit_vector")
    or t:match("^u?sfixed")
  then
    return "(others => '0')"
  elseif t == "boolean" then
    return "false"
  elseif t:match("^integer") or t:match("^natural") then
    return "0"
  elseif t:match("^positive") then
    return "1"
  elseif t == "time" then
    return "0 ns"
  end
end

---Signals can't have unconstrained array types (a VHDL-2008 port can).
---@param typ string
---@return string typ, string? note
local function constrain(typ)
  local t = typ:lower()
  if not typ:find("%(") and (t:match("_vector$") or t == "unsigned" or t == "signed" or t:match("^u?sfixed$")) then
    return typ .. "(7 downto 0)", "unconstrained port: pick the real width"
  end
  return typ
end

---@param p vhdl.Port
local function is_clock(p)
  local n = p.name:lower()
  return p.mode == "in" and (n:match("^clk") or n:match("clk$") or n:match("^clock") or n:match("clock$")) ~= nil
end

---@param p vhdl.Port
---@return boolean? active_low nil when not a reset
local function reset_polarity(p)
  local n = p.name:lower()
  if p.mode ~= "in" or not (n:match("rst") or n:match("reset")) then
    return nil
  end
  -- rst_n, rstn, resetn, arst_n, nrst, n_reset -> active low
  return (n:match("_n$") or n:match("rstn$") or n:match("resetn$") or n:match("^n_?rst") or n:match("^n_?reset")) ~= nil
end

---`label : entity lib.name generic map (...) port map (...);`
---@param e vhdl.Interface
---@param opts {label?:string, lib?:string, indent?:string, unit?:string, component?:boolean, generic_values?:boolean}
---@return string[]
function M.instance(e, opts)
  local ind, u = opts.indent or "", opts.unit or "  "
  local head = opts.component and e.name or ("entity %s.%s"):format(opts.lib or "work", e.name)
  local lines = { ("%s%s : %s"):format(ind, opts.label or ("u_" .. e.name), head) }
  local function map(kw, items, last_close)
    if #items == 0 then
      return
    end
    table.insert(lines, ("%s%s%s map ("):format(ind, u, kw))
    local w = maxlen(items, "name")
    for i, it in ipairs(items) do
      -- Generics: their default value inline (no constant to declare), unless the
      -- caller declares matching constants (testbenches do).
      local actual = (kw == "generic" and opts.generic_values and it.default) or it.name
      table.insert(lines, ("%s%s%s%s => %s%s"):format(ind, u, u, pad(it.name, w), actual, i < #items and "," or ""))
    end
    table.insert(lines, ind .. u .. ")" .. (last_close and ";" or ""))
  end
  map("generic", e.generics, #e.ports == 0)
  map("port", e.ports, true)
  if #e.generics == 0 and #e.ports == 0 then
    lines[1] = lines[1] .. ";"
  end
  return lines
end

---Signal (and constant, for generics) declarations matching the entity.
---@param e vhdl.Interface
---@param opts {indent?:string, init?:boolean, skip?:table<string,boolean>, constants?:boolean}
---@return string[]
function M.signals(e, opts)
  local ind, skip = opts.indent or "", opts.skip or {}
  local lines = {}
  local gens = opts.constants == false and {}
    or vim.tbl_filter(function(g)
      return not skip[g.name:lower()]
    end, e.generics)
  local w = maxlen(gens, "name")
  for _, g in ipairs(gens) do
    local val = g.default or zero(g) or "<value>"
    table.insert(lines, ("%sconstant %s : %s := %s;"):format(ind, pad(g.name, w), g.type, val))
  end
  local ports = vim.tbl_filter(function(p)
    return not skip[p.name:lower()]
  end, e.ports)
  w = maxlen(ports, "name")
  for _, p in ipairs(ports) do
    local init
    if opts.init and p.mode ~= "out" and p.mode ~= "buffer" then
      local pol = reset_polarity(p)
      if pol ~= nil then
        init = pol and "'0'" or "'1'" -- start in reset
      else
        init = p.default or zero(p)
      end
      if p.mode == "inout" and p.type:lower():match("^std_logic") then
        init = p.type:lower() == "std_logic" and "'Z'" or "(others => 'Z')"
      end
    end
    local typ, note = constrain(p.type)
    table.insert(
      lines,
      ("%ssignal %s : %s%s;%s"):format(
        ind,
        pad(p.name, w),
        typ,
        init and (" := " .. init) or "",
        note and (" -- TODO: " .. note) or ""
      )
    )
  end
  return lines
end

---@param e vhdl.Interface
---@param ind string
---@param u string
---@return string[]
function M.component(e, ind, u)
  local lines = { ("%scomponent %s is"):format(ind, e.name) }
  local function clause(kw, items, with_mode)
    if #items == 0 then
      return
    end
    table.insert(lines, ("%s%s%s ("):format(ind, u, kw))
    local w = maxlen(items, "name")
    for i, it in ipairs(items) do
      local mode = with_mode and (pad(it.mode, 6) .. " ") or ""
      local def = it.default and (" := " .. it.default) or ""
      table.insert(
        lines,
        ("%s%s%s%s : %s%s%s%s"):format(ind, u, u, pad(it.name, w), mode, it.type, def, i < #items and ";" or "")
      )
    end
    table.insert(lines, ind .. u .. ");")
  end
  clause("generic", e.generics, false)
  clause("port", e.ports, true)
  table.insert(lines, ("%send component %s;"):format(ind, e.name))
  return lines
end

---Enclosing architecture of the cursor: row of its `begin`, and names already declared.
---@param buf integer
---@return integer? begin_row 0-based
---@return table<string, boolean> declared
local function arch_region(buf)
  local declared = {}
  -- Reparse first: after an earlier edit the cached tree would miss new declarations.
  local has_parser, parser = pcall(vim.treesitter.get_parser, buf, "vhdl")
  if has_parser and parser then
    parser:parse(true)
  end
  local ok, node = pcall(vim.treesitter.get_node, { bufnr = buf })
  while ok and node and node:type() ~= "architecture_definition" do
    node = node:parent()
  end
  if not ok or not node then
    return nil, declared
  end
  local begin_row
  for child in node:iter_children() do
    if child:type() == "concurrent_block" then
      begin_row = child:start()
    elseif child:type() == "architecture_head" then
      local src = vim.treesitter.get_node_text(child, buf):lower()
      for names in src:gmatch("signal%s+([^:]+):") do
        for n in names:gmatch("[%w_]+") do
          declared[n] = true
        end
      end
      for n in src:gmatch("constant%s+([%w_]+)") do
        declared[n] = true
      end
    end
  end
  -- The architecture's own ports are already in scope, too.
  local own = entity.from_buf(buf)
  if own then
    for _, p in ipairs(own.ports) do
      declared[p.name:lower()] = true
    end
    for _, g in ipairs(own.generics) do
      declared[g.name:lower()] = true
    end
  end
  return begin_row, declared
end

---Pick an entity from the project (excluding testbenches), then call `cb`.
---@param cb fun(e: vhdl.Interface, ent: vhdl.Entity)
function M.pick_entity(cb)
  local root = project.root()
  local ents = vim.tbl_filter(function(x)
    return not x.is_tb
  end, project.entities(root))
  if #ents == 0 then
    return vim.notify("No entities found under " .. root, vim.log.levels.WARN, { title = "vhdl" })
  end
  vim.ui.select(ents, {
    prompt = "Entity",
    format_item = function(x)
      return ("%s.%s  (%s)"):format(x.lib, x.name, vim.fn.fnamemodify(x.path, ":~:."))
    end,
  }, function(choice)
    if not choice then
      return
    end
    local e = entity.from_file(choice.path, choice.name)
    if not e then
      return vim.notify("Could not parse " .. choice.name, vim.log.levels.ERROR, { title = "vhdl" })
    end
    cb(e, choice)
  end)
end

---Library name to use when referring to `ent` from the current buffer.
local function lib_ref(ent)
  local here = vim.api.nvim_buf_get_name(0)
  for _, f in ipairs(project.files(project.root())) do
    if f.path == here then
      return f.lib == ent.lib and "work" or ent.lib
    end
  end
  return "work"
end

---Add the entity's library/use clauses that this buffer lacks (its port types may
---come from numeric_std or a project package), just above the first design unit.
---@param buf integer
---@param e vhdl.Interface
---@param lib string how this buffer refers to the entity's library
---@return integer added
local function add_context(buf, e, lib)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local have, last_ctx, first_unit = {}, nil, nil
  local function norm(l)
    return vim.trim(l:lower():gsub("%s+", " "))
  end
  for i, l in ipairs(lines) do
    local low = l:lower()
    if low:match("^%s*library%s") or low:match("^%s*use%s") or low:match("^%s*context%s") then
      have[norm(l)] = true
      last_ctx = i
    elseif low:match("^%s*entity%s") or low:match("^%s*architecture%s") or low:match("^%s*package%s") then
      first_unit = i
      break
    end
  end
  local missing = {}
  if lib ~= "work" and not have[norm("library " .. lib .. ";")] then
    table.insert(missing, "library " .. lib .. ";")
  end
  for _, c in ipairs(e.context) do
    if lib ~= "work" then
      -- `work` in the entity's file means the entity's own library.
      c = c:gsub("([%s,])[wW][oO][rR][kK]%.", "%1" .. lib .. ".")
    end
    if not have[norm(c)] and not norm(c):match("^library work") then
      have[norm(c)] = true
      table.insert(missing, c)
    end
  end
  if #missing > 0 then
    local at = last_ctx or ((first_unit or 1) - 1)
    vim.api.nvim_buf_set_lines(buf, at, at, false, missing)
  end
  return #missing
end

---Insert an instance of a picked entity below the cursor, declare the signals it
---needs (that aren't declared yet) before the architecture's `begin`, and add any
---use clauses its port types need.
function M.instantiate()
  local buf = vim.api.nvim_get_current_buf()
  M.pick_entity(function(e, ent)
    local u = indent_unit(buf)
    -- Tree-sitter state must be read before the buffer is edited.
    local begin_row, declared = arch_region(buf)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    if begin_row and row <= begin_row then
      return vim.notify(
        "Put the cursor in the architecture body (after `begin`)",
        vim.log.levels.WARN,
        { title = "vhdl" }
      )
    end
    -- Unique label: u_counter, u_counter_1, ...
    local text_all = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):lower()
    local label, n = "u_" .. e.name, 0
    while text_all:find("%f[%w_]" .. label:lower() .. "%s*:") do
      n = n + 1
      label = ("u_%s_%d"):format(e.name, n)
    end
    local line = vim.api.nvim_get_current_line()
    local ind = line:match("^%s*")
    if line:match("^%s*$") then
      -- Blank line: indent like the code above it (the concurrent statements).
      local above = vim.fn.prevnonblank(row)
      local text = above > 0 and vim.fn.getline(above) or ""
      ind = text:lower():match("^%s*begin%s*$") and (text:match("^%s*") .. u) or text:match("^%s*")
    end
    local lib = lib_ref(ent)
    vim.api.nvim_buf_set_lines(
      buf,
      row,
      row,
      false,
      M.instance(e, { label = label, lib = lib, indent = ind, unit = u, generic_values = true })
    )

    local nsigs = 0
    if begin_row then
      local sigs = M.signals(e, { indent = u, skip = declared, constants = false })
      nsigs = #sigs
      if nsigs > 0 then
        vim.api.nvim_buf_set_lines(buf, begin_row, begin_row, false, sigs)
        row = row + nsigs
      end
    end
    local nctx = add_context(buf, e, lib)
    row = row + nctx
    vim.notify(
      ("Inserted %s, %d signal(s), %d use clause(s)"):format(label, nsigs, nctx),
      vim.log.levels.INFO,
      { title = "vhdl" }
    )
    vim.api.nvim_win_set_cursor(0, { row + 1, #ind })
  end)
end

---Insert only the component declaration of a picked entity.
function M.insert_component()
  local buf = vim.api.nvim_get_current_buf()
  M.pick_entity(function(e)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    local ind = vim.api.nvim_get_current_line():match("^%s*")
    vim.api.nvim_buf_set_lines(buf, row, row, false, M.component(e, ind, indent_unit(buf)))
  end)
end

---Insert only the signal declarations for a picked entity.
function M.insert_signals()
  local buf = vim.api.nvim_get_current_buf()
  M.pick_entity(function(e)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    local ind = vim.api.nvim_get_current_line():match("^%s*")
    local _, declared = arch_region(buf)
    vim.api.nvim_buf_set_lines(buf, row, row, false, M.signals(e, { indent = ind, skip = declared, constants = false }))
  end)
end

---Full self-checking-ready testbench text for `e`.
---@param e vhdl.Interface
---@param u string indent unit
---@return string[]
function M.testbench_lines(e, u)
  local tb = e.name .. "_tb"
  local clk, rst, rst_low
  for _, p in ipairs(e.ports) do
    if not clk and is_clock(p) then
      clk = p.name
    end
    local pol = reset_polarity(p)
    if not rst and pol ~= nil then
      rst, rst_low = p.name, pol
    end
  end

  local L = {}
  local function add(...)
    for _, l in ipairs({ ... }) do
      table.insert(L, l)
    end
  end
  local function addl(list)
    for _, l in ipairs(list) do
      table.insert(L, l)
    end
  end

  add("-- Testbench for " .. e.name .. ".", "")
  local ctx = vim.deepcopy(e.context)
  local have = table.concat(ctx, "\n"):lower()
  if #ctx == 0 or not have:find("std_logic_1164") then
    table.insert(ctx, 1, "use ieee.std_logic_1164.all;")
    table.insert(ctx, 1, "library ieee;")
  end
  if not have:find("numeric_std") then
    table.insert(ctx, "use ieee.numeric_std.all;")
  end
  addl(ctx)
  add("", ("entity %s is"):format(tb), ("end entity %s;"):format(tb), "")
  add(("architecture sim of %s is"):format(tb))
  if clk then
    add(u .. "constant CLK_PERIOD : time := 10 ns;")
  end
  local sigs = M.signals(e, { indent = u, init = true })
  if clk then
    -- The clock must start at a known level for `not clk` to toggle.
    for i, l in ipairs(sigs) do
      if l:match("signal%s+" .. vim.pesc(clk) .. "%s") and not l:find(":=") then
        sigs[i] = l:gsub(";$", " := '0';")
      end
    end
  end
  addl(sigs)
  add(u .. "signal sim_done : boolean := false;", "begin")
  if clk then
    add(u .. "-- Stops toggling once sim_done is set, so the simulation ends on its own.")
    add(("%s%s <= not %s after CLK_PERIOD / 2 when not sim_done;"):format(u, clk, clk), "")
  end
  addl(M.instance(e, { label = "dut", lib = "work", indent = u, unit = u }))
  add("", u .. "stimulus : process", u .. "begin")
  local uu = u .. u
  if rst then
    add(("%s%s <= '%s';"):format(uu, rst, rst_low and "0" or "1"))
    add(clk and (uu .. "wait for 5 * CLK_PERIOD;") or (uu .. "wait for 50 ns;"))
    add(("%s%s <= '%s';"):format(uu, rst, rst_low and "1" or "0"))
  end
  if clk then
    add(("%swait until rising_edge(%s);"):format(uu, clk))
  end
  add(
    "",
    uu .. "-- Drive inputs and check outputs here, e.g.",
    uu .. '-- assert q = x"3" report "q wrong: " & to_hstring(q) severity error;',
    ""
  )
  add(clk and (uu .. "wait for 100 * CLK_PERIOD;") or (uu .. "wait for 1 us;"))
  add(uu .. 'report "Simulation finished" severity note;', uu .. "sim_done <= true;", uu .. "wait;")
  add(u .. "end process stimulus;", ("end architecture sim;"):format())
  return L
end

---Create a testbench for the entity in the current buffer. Claude writes and
---verifies the stimulus and checks (vhdl/claude.lua); with `plain`, or without the
---`claude` CLI, it is just the skeleton. An existing testbench is opened, or
---regenerated if you choose so.
---@param plain? boolean
function M.testbench(plain)
  local claude = require("vhdl.claude")
  if claude.job then
    return vim.ui.select({ "Keep going", "Cancel it" }, {
      prompt = "Claude is still writing " .. claude.job.tb,
    }, function(_, idx)
      if idx == 2 then
        claude.cancel()
      end
    end)
  end
  local e = entity.from_buf(0)
  if not e then
    return vim.notify("No entity in this buffer", vim.log.levels.WARN, { title = "vhdl" })
  end
  local root = project.root()
  local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
  for _, d in ipairs({ "tb", "sim", "test", "tests", "testbench", "verif" }) do
    if vim.fn.isdirectory(root .. "/" .. d) == 1 then
      dir = root .. "/" .. d
      break
    end
  end
  local ext = vim.fn.expand("%:e")
  local path = ("%s/%s_tb.%s"):format(dir, e.name, ext ~= "" and ext or "vhd")
  local skeleton = M.testbench_lines(e, indent_unit(0))
  local dut_path = vim.api.nvim_buf_get_name(0)
  local use_claude = not plain and claude.available()
  local function generate()
    if use_claude then
      claude.testbench({
        e = e,
        dut_path = dut_path,
        tb_path = path,
        root = root,
        skeleton = skeleton,
      })
    else
      vim.fn.writefile(skeleton, path)
      vim.cmd.edit(vim.fn.fnameescape(path))
      vim.notify("Wrote " .. vim.fn.fnamemodify(path, ":~:."), vim.log.levels.INFO, { title = "vhdl" })
    end
  end
  if not vim.uv.fs_stat(path) then
    return generate()
  end
  local redo = use_claude and "Regenerate with Claude (old one goes to build/claude/)"
    or "Overwrite with the plain skeleton"
  vim.ui.select({ "Open it", redo }, {
    prompt = vim.fs.basename(path) .. " already exists",
  }, function(_, idx)
    if idx == 1 then
      vim.cmd.edit(vim.fn.fnameescape(path))
    elseif idx == 2 then
      generate()
    end
  end)
end

return M
