-- Project model shared by the simulator, the generators and the menu.
--
-- One source of truth: vhdl_ls.toml. Its [libraries] section already tells the LSP
-- which files go into which library, so the simulator reads the same file instead
-- of keeping a second list (Questa's modelsim.ini + compile script, collapsed).
-- Without a vhdl_ls.toml every .vhd/.vhdl under the root goes into `work`.
--
-- NVC (unlike `ghdl -i/-m`) wants files in dependency order, so each file is
-- scanned for the units it defines and the units it uses, and topologically sorted.
local M = {}

M.build_dir = "build"

-- Libraries that come with the simulator; references to them are not project deps.
local builtin_libs = { ieee = true, std = true, ieee_proposed = true, synopsys = true, vital = true }

---@param buf? integer
---@return string
function M.root(buf)
  buf = buf or 0
  local name = vim.api.nvim_buf_get_name(buf)
  return vim.fs.root(buf, { "vhdl_ls.toml", ".vhdl_ls.toml", ".git" })
    or (name ~= "" and vim.fs.dirname(name))
    or vim.uv.cwd()
end

---@param path string
---@return string?
local function read(path)
  local fd = io.open(path, "r")
  if not fd then
    return nil
  end
  local s = fd:read("*a")
  fd:close()
  return s
end
M.read = read

---Parse the [libraries] part of vhdl_ls.toml. Handles the two spellings rust_hdl
---documents: `lib.files = [...]` under [libraries], and a `[libraries.lib]` table.
---@param text string
---@return {name:string, files:string[], third_party:boolean}[]
function M.parse_toml(text)
  local libs, by_name = {}, {}
  local function lib(name)
    name = name:gsub('^"(.*)"$', "%1")
    if not by_name[name] then
      by_name[name] = { name = name, files = {}, third_party = false }
      table.insert(libs, by_name[name])
    end
    return by_name[name]
  end
  -- Strip comments, but not `#` inside strings (good enough: globs rarely hold `#`).
  text = text:gsub("#[^\n\"']*\n", "\n")
  local section, current = nil, nil
  local lines = vim.split(text, "\n")
  local i = 1
  while i <= #lines do
    local line = vim.trim(lines[i])
    local header = line:match("^%[([^%]]+)%]$")
    if header then
      section = header
      local name = header:match("^libraries%.(.+)$")
      current = name and lib(name) or nil
    elseif section and section:match("^libraries") then
      local key, rest = line:match('^([%w_%."%-]+)%s*=%s*(.*)$')
      if key then
        -- Arrays may span lines; keep reading until the brackets balance.
        if rest:sub(1, 1) == "[" then
          while not rest:find("%]") and i < #lines do
            i = i + 1
            rest = rest .. " " .. vim.trim(lines[i])
          end
        end
        local libname, field = key:match("^(.-)%.([%w_]+)$")
        if not libname then
          libname, field = current and current.name, key
        end
        if libname then
          local l = lib(libname)
          if field == "files" then
            for glob in rest:gmatch("[\"']([^\"']+)[\"']") do
              table.insert(l.files, glob)
            end
          elseif field == "is_third_party" then
            l.third_party = rest:match("^true") ~= nil
          end
        end
      end
    end
    i = i + 1
  end
  return libs
end

---Libraries for a project root.
---@param root string
---@return {name:string, files:string[], third_party:boolean}[]
function M.libraries(root)
  for _, name in ipairs({ "vhdl_ls.toml", ".vhdl_ls.toml" }) do
    local text = read(root .. "/" .. name)
    if text then
      local libs = M.parse_toml(text)
      if #libs > 0 then
        return libs
      end
    end
  end
  return { { name = "work", files = { "**/*.vhd", "**/*.vhdl" }, third_party = false } }
end

---Every project source file with its library. Third-party libraries (vendor
---primitives the LSP should know about) are skipped: they are usually huge and
---precompiled; point the simulator at them with vim.g.vhdl_sim_flags instead.
---@param root string
---@return {path:string, lib:string}[]
function M.files(root)
  local out, seen = {}, {}
  local skip = "/" .. M.build_dir .. "/"
  for _, l in ipairs(M.libraries(root)) do
    if not l.third_party then
      for _, glob in ipairs(l.files) do
        -- $VAR / ${VAR}, as rust_hdl allows. (Not vim.fn.expand: that also globs.)
        glob = glob:gsub("%${?([%w_]+)}?", function(v)
          return vim.env[v]
        end)
        if not glob:match("^/") then
          glob = root .. "/" .. glob
        end
        for _, path in ipairs(vim.fn.glob(glob, true, true)) do
          path = vim.fs.normalize(path)
          if not seen[path] and not path:find(skip, 1, true) then
            seen[path] = true
            table.insert(out, { path = path, lib = l.name })
          end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    return a.path < b.path
  end)
  return out
end

---Lowercased source with comments and string literals removed, so that
---`report "entity foo is broken"` can't look like a declaration.
---@param src string
---@return string
local function clean(src)
  src = src:gsub("/%*.-%*/", " ")
  src = src:gsub("%-%-[^\n]*", "")
  src = src:gsub('"[^"\n]*"', '""')
  return src:lower()
end
M.clean = clean

---@class vhdl.Unit
---@field kind "entity"|"package"|"body"|"architecture"|"configuration"|"context"
---@field name string
---@field of? string entity an architecture/configuration belongs to

---@class vhdl.FileInfo
---@field path string
---@field lib string
---@field units vhdl.Unit[]
---@field deps {lib:string, unit:string}[] library "work" means the file's own library
---@field entities {name:string, has_ports:boolean}[]

local cache = {} ---@type table<string, {mtime:integer, info:vhdl.FileInfo}>

---@param path string
---@param lib string
---@return vhdl.FileInfo
function M.scan(path, lib)
  local stat = vim.uv.fs_stat(path)
  local mtime = stat and stat.mtime.sec * 1e9 + stat.mtime.nsec or 0
  local hit = cache[path]
  if hit and hit.mtime == mtime and hit.info.lib == lib then
    return hit.info
  end
  local info = M.parse_src(read(path) or "")
  info.path, info.lib = path, lib
  cache[path] = { mtime = mtime, info = info }
  return info
end

---Units, dependencies and entities declared in VHDL source text.
---@param src string
---@return vhdl.FileInfo (without path/lib)
function M.parse_src(src)
  src = clean(src)
  local info = { units = {}, deps = {}, entities = {} }
  local id = "([%a][%w_]*)"

  for pos, name in src:gmatch("()%f[%w_]entity%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "entity", name = name })
    -- Ports, if any, come before the entity's first `end`.
    local stop = src:find("%f[%w_]end%f[^%w_]", pos) or #src
    local head = src:sub(pos, stop)
    table.insert(info.entities, { name = name, has_ports = head:find("%f[%w_]port%s*%(") ~= nil })
  end
  -- Also matches `package foo is new lib.generic_pkg` (its dep is picked up below).
  for name in src:gmatch("%f[%w_]package%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "package", name = name })
  end
  for name in src:gmatch("%f[%w_]package%s+body%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "body", name = name })
    table.insert(info.deps, { lib = "work", unit = name })
  end
  for name, ent in src:gmatch("%f[%w_]architecture%s+" .. id .. "%s+of%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "architecture", name = name, of = ent })
    table.insert(info.deps, { lib = "work", unit = ent })
  end
  for name, ent in src:gmatch("%f[%w_]configuration%s+" .. id .. "%s+of%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "configuration", name = name, of = ent })
    table.insert(info.deps, { lib = "work", unit = ent })
  end
  for name in src:gmatch("%f[%w_]context%s+" .. id .. "%s+is%f[^%w_]") do
    table.insert(info.units, { kind = "context", name = name })
  end

  local function dep(l, u)
    if not builtin_libs[l] then
      table.insert(info.deps, { lib = l, unit = u })
    end
  end
  -- `use a.b.all, c.d;`  `context a.b;`
  for clause in src:gmatch("%f[%w_]use%s+([^;]+);") do
    for l, u in clause:gmatch(id .. "%s*%.%s*" .. id) do
      dep(l, u)
    end
  end
  for l, u in src:gmatch("%f[%w_]context%s+" .. id .. "%s*%.%s*" .. id .. "%s*;") do
    dep(l, u)
  end
  -- Direct instantiation needs the entity analysed first; components don't.
  for l, u in src:gmatch("%f[%w_]entity%s+" .. id .. "%s*%.%s*" .. id) do
    dep(l, u)
  end
  for l, u in src:gmatch("%f[%w_]configuration%s+" .. id .. "%s*%.%s*" .. id .. "%f[^%w_]") do
    dep(l, u)
  end
  -- Package / subprogram instantiation: `is new lib.generic_pkg`.
  for l, u in src:gmatch("%f[%w_]is%s+new%s+" .. id .. "%s*%.%s*" .. id) do
    dep(l, u)
  end
  -- Component instantiation (`u : [component] name port map`). Not needed for
  -- analysis order, but it is for elaboration, so it counts for the closure.
  for u in src:gmatch(":%s*component%s+" .. id) do
    dep("work", u)
  end
  for _, kw in ipairs({ "port", "generic" }) do
    for u in src:gmatch(":%s*" .. id .. "%s+" .. kw .. "%s+map%f[^%w_]") do
      dep("work", u)
    end
  end

  return info
end

---Files in an order the simulator can analyse them in.
---@param files {path:string, lib:string}[]
---@return vhdl.FileInfo[]
function M.compile_order(files)
  local infos, provider = {}, {}
  for _, f in ipairs(files) do
    local info = M.scan(f.path, f.lib)
    table.insert(infos, info)
    for _, u in ipairs(info.units) do
      -- Bodies and architectures don't satisfy `use`; only primary units do.
      if u.kind ~= "body" and u.kind ~= "architecture" then
        provider[info.lib .. "." .. u.name] = provider[info.lib .. "." .. u.name] or info
      end
    end
  end

  local order, state = {}, {} -- state: nil = new, 1 = visiting, 2 = done
  local function visit(info)
    if state[info] then
      return -- done, or a cycle: let the simulator report it
    end
    state[info] = 1
    for _, d in ipairs(info.deps) do
      local lib = d.lib == "work" and info.lib or d.lib
      local p = provider[lib .. "." .. d.unit]
      if p and p ~= info then
        visit(p)
      end
    end
    state[info] = 2
    table.insert(order, info)
  end
  for _, info in ipairs(infos) do
    visit(info)
  end
  return order
end

---Only the files `top` needs: what it uses, transitively, plus the architectures
---and package bodies of everything it pulls in. A half-edited unrelated file then
---can't block a simulation.
---@param files {path:string, lib:string}[]
---@param lib string
---@param top string
---@return vhdl.FileInfo[] in compile order
function M.closure(files, lib, top)
  local primary, secondary = {}, {} -- "lib.unit" -> info / list of infos
  local infos = {}
  for _, f in ipairs(files) do
    local info = M.scan(f.path, f.lib)
    table.insert(infos, info)
    for _, u in ipairs(info.units) do
      if u.kind == "architecture" or u.kind == "body" or u.kind == "configuration" then
        local key = info.lib .. "." .. (u.of or u.name)
        secondary[key] = secondary[key] or {}
        table.insert(secondary[key], info)
      else
        primary[info.lib .. "." .. u.name] = primary[info.lib .. "." .. u.name] or info
      end
    end
  end
  local keep, queue = {}, {}
  local function want(key)
    local list = vim.list_extend({ primary[key] }, secondary[key] or {}) -- primary may be nil
    for _, info in pairs(list) do
      if not keep[info] then
        keep[info] = true
        table.insert(queue, info)
      end
    end
  end
  want(lib .. "." .. top)
  while #queue > 0 do
    local info = table.remove(queue)
    for _, u in ipairs(info.units) do
      want(info.lib .. "." .. (u.of or u.name))
    end
    for _, d in ipairs(info.deps) do
      want((d.lib == "work" and info.lib or d.lib) .. "." .. d.unit)
    end
  end
  return vim.tbl_filter(function(info)
    return keep[info]
  end, M.compile_order(files))
end

---@class vhdl.Entity
---@field name string
---@field lib string
---@field path string
---@field is_tb boolean

---All entities in the project.
---@param root string
---@return vhdl.Entity[]
function M.entities(root)
  local out = {}
  for _, f in ipairs(M.files(root)) do
    local info = M.scan(f.path, f.lib)
    for _, e in ipairs(info.entities) do
      local tb_name = e.name:match("_tb$")
        or e.name:match("^tb_")
        or e.name:match("_tb_")
        or e.name:match("testbench")
        or e.name:match("^tb$")
      table.insert(out, {
        name = e.name,
        lib = f.lib,
        path = f.path,
        is_tb = (not e.has_ports) or tb_name ~= nil,
      })
    end
  end
  return out
end

---Testbenches that instantiate `name` (directly, or as a component).
---@param root string
---@param name string
---@return vhdl.Entity[]
function M.testbenches_for(root, name)
  local out = {}
  local pat_direct = "%f[%w_]entity%s+[%w_]+%s*%.%s*" .. name .. "%f[^%w_]"
  local pat_comp = ":%s*" .. name .. "%s+[pg][oe][rn][te]"
  local pat_comp2 = ":%s*component%s+" .. name .. "%f[^%w_]"
  for _, e in ipairs(M.entities(root)) do
    if e.is_tb and e.name ~= name then
      local src = clean(read(e.path) or "")
      if src:find(pat_direct) or src:find(pat_comp) or src:find(pat_comp2) then
        table.insert(out, e)
      end
    end
  end
  return out
end

return M
