-- Entity interface extraction (generics + ports) with tree-sitter.
--
-- Uses a string parser, so it works on any file in the project, not just on
-- loaded buffers. Only node *kinds* are relied on; the text of each piece is
-- taken verbatim, so odd types (`unsigned(WIDTH - 1 downto 0)`, records,
-- VHDL-2008 unconstrained arrays) come through unchanged.
local M = {}

---@class vhdl.Port
---@field name string
---@field mode? string in|out|inout|buffer|linkage (nil for generics)
---@field type string
---@field default? string

---@class vhdl.Interface
---@field name string
---@field generics vhdl.Port[]
---@field ports vhdl.Port[]
---@field context string[] library/use lines in front of the entity

---@param node TSNode
---@param src string
local function text(node, src)
  return (vim.treesitter.get_node_text(node, src):gsub("%-%-[^\n]*", ""):gsub("%s+", " "))
end

---First descendant (depth-first) of the given type.
---@param node TSNode
---@param type string
---@return TSNode?
local function find(node, type)
  for child in node:iter_children() do
    if child:type() == type then
      return child
    end
    local hit = find(child, type)
    if hit then
      return hit
    end
  end
end

---@param decl TSNode interface_declaration
---@param src string
---@return vhdl.Port[]
local function parse_decl(decl, src)
  local names = {}
  local idl = find(decl, "identifier_list")
  if idl then
    for child in idl:iter_children() do
      if child:named() then
        table.insert(names, text(child, src))
      end
    end
  end
  local mode_node = find(decl, "mode")
  local subtype = find(decl, "subtype_indication")
  local init = find(decl, "initialiser")
  local mode = mode_node and text(mode_node, src):lower() or nil
  local typ = subtype and text(subtype, src)
  local default = init and vim.trim((text(init, src):gsub("^%s*:=%s*", "")))
  if not typ then
    -- Anything the grammar spells differently: fall back to plain text,
    -- `names : [mode] type [:= default]`.
    local rhs = vim.trim(text(decl, src):match(":%s*(.*)$") or "")
    local m, rest = rhs:match("^(%a+)%s+(.*)$")
    if m and ({ ["in"] = 1, out = 1, inout = 1, buffer = 1, linkage = 1 })[m:lower()] then
      mode, rhs = m:lower(), rest
    end
    typ, default = rhs:match("^(.-)%s*:=%s*(.*)$")
    typ = typ or rhs
  end
  local out = {}
  for _, n in ipairs(names) do
    table.insert(out, { name = n, mode = mode, type = vim.trim(typ or ""), default = default })
  end
  return out
end

---@param clause TSNode generic_clause | port_clause
---@param src string
---@param with_mode boolean
local function parse_clause(clause, src, with_mode)
  local out = {}
  local list = find(clause, "interface_list")
  if not list then
    return out
  end
  for decl in list:iter_children() do
    if decl:named() and decl:type():match("^interface_") then
      for _, p in ipairs(parse_decl(decl, src)) do
        if not with_mode then
          p.mode = nil
        elseif not p.mode then
          p.mode = "in" -- VHDL default mode
        end
        table.insert(out, p)
      end
    end
  end
  return out
end

---All entities declared in `src`.
---@param src string
---@return vhdl.Interface[]
function M.parse(src)
  local ok, parser = pcall(vim.treesitter.get_string_parser, src, "vhdl")
  if not ok then
    error("tree-sitter vhdl parser missing; run :TSInstall vhdl")
  end
  local root = parser:parse()[1]:root()
  local out = {}
  local context = {}
  for unit in root:iter_children() do
    -- design_unit: context clauses, then one library unit.
    for child in unit:iter_children() do
      local t = child:type()
      if t == "library_clause" or t == "use_clause" or t == "context_reference" then
        table.insert(context, vim.trim(text(child, src)))
      elseif t == "entity_declaration" then
        local name_node = child:field("entity")[1] or find(child, "identifier")
        local head = find(child, "entity_head")
        local gen = head and find(head, "generic_clause")
        local port = head and find(head, "port_clause")
        table.insert(out, {
          name = name_node and text(name_node, src) or "?",
          generics = gen and parse_clause(gen, src, false) or {},
          ports = port and parse_clause(port, src, true) or {},
          context = context,
        })
      end
    end
    if unit:type() == "design_unit" then
      context = {}
    end
  end
  return out
end

---Interface of entity `name` in file `path` (first entity if name is nil).
---@param path string
---@param name? string
---@return vhdl.Interface?
function M.from_file(path, name)
  local src = require("vhdl.project").read(path)
  if not src then
    return nil
  end
  for _, e in ipairs(M.parse(src)) do
    if not name or e.name:lower() == name:lower() then
      return e
    end
  end
end

---Interface of the entity declared in a buffer.
---@param buf? integer
---@return vhdl.Interface?
function M.from_buf(buf)
  buf = buf or 0
  local src = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  return M.parse(src)[1]
end

return M
