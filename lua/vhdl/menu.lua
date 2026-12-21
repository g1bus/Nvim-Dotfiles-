-- The VHDL action menu (<leader>vv): every action and every template in one
-- fuzzy-searchable list, so nothing has to be memorised.
local M = {}

---Custom templates from snippets/vhdl.json (the same file blink.cmp completes from).
---@return {name:string, prefix:string, body:string, desc?:string}[]
function M.templates()
  local path = vim.fn.stdpath("config") .. "/snippets/vhdl.json"
  local ok, data = pcall(vim.json.decode, require("vhdl.project").read(path) or "")
  if not ok or type(data) ~= "table" then
    return {}
  end
  local out = {}
  for name, s in pairs(data) do
    local prefix = type(s.prefix) == "table" and s.prefix[1] or s.prefix
    local body = type(s.body) == "table" and table.concat(s.body, "\n") or s.body
    table.insert(out, { name = name, prefix = prefix, body = body, desc = s.description })
  end
  table.sort(out, function(a, b)
    return a.name < b.name
  end)
  return out
end

---Expand a snippet body on a fresh line below the cursor.
---@param body string
function M.insert_template(body)
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local line = vim.api.nvim_get_current_line()
  local ind = line:match("^%s*")
  if line:match("^%s*$") then
    row = row - 1 -- reuse the empty line
  else
    vim.api.nvim_buf_set_lines(0, row, row, false, { ind })
  end
  vim.api.nvim_win_set_cursor(0, { row + 1, #ind })
  vim.cmd("startinsert!")
  vim.schedule(function()
    vim.snippet.expand(body)
  end)
end

---@return {icon:string, text:string, key?:string, action:fun()}[]
local function items()
  local sim = require("vhdl.sim")
  local gen = require("vhdl.gen")
  local list = {
    {
      icon = "󰐊",
      text = "Simulate this testbench / this entity's testbench",
      key = "<leader>vs",
      action = sim.sim_current,
    },
    {
      icon = "󰐊",
      text = "Simulate with stop time / generics…",
      key = "<leader>vS",
      action = sim.sim_with_options,
    },
    { icon = "󰐊", text = "Simulate: pick a testbench", key = "<leader>vt", action = sim.sim_pick },
    { icon = "󰑖", text = "Re-run last simulation", key = "<leader>vr", action = sim.rerun },
    { icon = "󰈈", text = "Toggle watch mode (re-simulate on save)", key = "<leader>vW", action = sim.toggle_watch },
    {
      icon = "󰸧",
      text = "Open waveform viewer",
      key = "<leader>vw",
      action = function()
        sim.wave()
      end,
    },
    { icon = "󰙨", text = "Compile whole project", key = "<leader>vc", action = sim.compile },
    { icon = "󰄬", text = "Code coverage report (NVC)", key = "<leader>vC", action = sim.coverage },
    {
      icon = "󰙨",
      text = "Run VUnit (run.py)",
      action = function()
        sim.vunit()
      end,
    },
    {
      icon = "󰆍",
      text = "Toggle simulation output",
      key = "<leader>vo",
      action = function()
        require("overseer").toggle()
      end,
    },
    {
      icon = "󰙅",
      text = "Generate testbench for this entity (Claude writes + verifies)",
      key = "<leader>vg",
      action = function()
        gen.testbench()
      end,
    },
    {
      icon = "󰙅",
      text = "Generate testbench skeleton only",
      key = "<leader>vG",
      action = function()
        gen.testbench(true)
      end,
    },
    {
      icon = "󰜺",
      text = "Cancel Claude testbench generation",
      action = function()
        require("vhdl.claude").cancel()
      end,
    },
    {
      icon = "󰡀",
      text = "Instantiate entity (+ declare its signals)",
      key = "<leader>vi",
      action = gen.instantiate,
    },
    { icon = "󰡀", text = "Insert component declaration", key = "<leader>vk", action = gen.insert_component },
    { icon = "󰡀", text = "Insert signal declarations for entity", key = "<leader>vd", action = gen.insert_signals },
    {
      icon = "",
      text = "Create / open vhdl_ls.toml",
      key = "<leader>vl",
      action = function()
        vim.cmd("Vhdl lsinit")
      end,
    },
    {
      icon = "",
      text = "Restart vhdl_ls",
      key = "<leader>vR",
      action = function()
        vim.cmd("lsp restart vhdl_ls")
      end,
    },
    {
      icon = "󰘳",
      text = "Install OSVVM into NVC",
      action = function()
        sim.install("osvvm")
      end,
    },
    {
      icon = "󰘳",
      text = "Install UVVM into NVC",
      action = function()
        sim.install("uvvm")
      end,
    },
    {
      icon = "",
      text = "Show toolchain status",
      action = function()
        vim.cmd("Vhdl info")
      end,
    },
  }
  for _, t in ipairs(M.templates()) do
    table.insert(list, {
      icon = "",
      text = ("Template: %s"):format(t.name),
      key = t.prefix,
      action = function()
        M.insert_template(t.body)
      end,
    })
  end
  return list
end

function M.open()
  local list = items()
  local w = 0
  for _, it in ipairs(list) do
    w = math.max(w, vim.fn.strdisplaywidth(it.text))
  end
  vim.ui.select(list, {
    prompt = "VHDL",
    format_item = function(it)
      local key = it.key and ("  " .. it.key) or ""
      return ("%s  %s%s%s"):format(it.icon, it.text, string.rep(" ", w - vim.fn.strdisplaywidth(it.text)), key)
    end,
  }, function(it)
    if it then
      it.action()
    end
  end)
end

return M
