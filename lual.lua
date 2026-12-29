-- LUAL: the Lua Oriented Algorithmic Language. Compiles to Lua!!
-- 'Tis a single file program with no dependencies 
-- by Softwave 2027 
-- https://s0ftwave.net/

local lual = { version = "0.1.0" }

local function set(s)
  local t = {}
  for w in s:gmatch("%S+") do t[w] = true end
  return t
end

local KEYWORDS = set "let fn struct if elseif else while for in break continue return try true false nil"
local LUA_KEYWORDS = set [[and break do else elseif end false for function goto if in
  local nil not or repeat return then true until while]]
local OPS = {
  set "... ??= ..= ~/=",
  set "-> == != <= >= && || ?? += -= *= /= %= ++ -- .. ** ~/",
  set "+ - * / % # = < > ! ? : ; , . ( ) { } [ ]",
}

local function fail(name, line, col, msg)
  error({ lual = ("%s:%d:%d: %s"):format(name, line, col, msg) }, 0)
end

---------------------------------------------------------------- lexer

local ESCAPES = { n = "\n", t = "\t", r = "\r", a = "\a", b = "\b", f = "\f", v = "\v",
  ["\\"] = "\\", ['"'] = '"', ["'"] = "'", ["{"] = "{", ["}"] = "}", ["\n"] = "\n" }

local function utf8_encode(c)
  if c < 0x80 then return string.char(c) end
  local out, first = "", 0x40
  local lead = 0x80
  while c >= first do
    out = string.char(0x80 + c % 64) .. out
    c = math.floor(c / 64)
    lead = lead + first
    first = first / 2
  end
  return string.char(lead + c) .. out
end

local function lex(src, name)
  src = src:gsub("\r\n", "\n")
  local pos, line, bol = 1, 1, 1
  if src:sub(1, 1) == "#" then pos = src:find("\n", 1, true) or #src + 1 end

  local function err(msg, l, c) fail(name, l or line, c or pos - bol + 1, msg) end
  local function newline(at) line = line + 1; bol = at + 1 end
  local scan

  -- reads a quoted string; returns a list of strings and token lists
  local function quoted(q)
    local l, c = line, pos - bol + 1
    local parts, buf = {}, {}
    pos = pos + 1
    while true do
      local ch = src:sub(pos, pos)
      if ch == "" or (ch == "\n" and q ~= "`") then
        err("unterminated string", l, c)
      elseif ch == q then
        pos = pos + 1
        break
      elseif q == "`" then
        if ch == "\n" then newline(pos) end
        buf[#buf + 1] = ch
        pos = pos + 1
      elseif ch == "\\" then
        local e = src:sub(pos + 1, pos + 1)
        local dec = src:match("^%d%d?%d?", pos + 1)
        local hex = src:match("^x(%x%x)", pos + 1)
        local uni = src:match("^u{(%x+)}", pos + 1)
        if ESCAPES[e] then
          buf[#buf + 1] = ESCAPES[e]
          if e == "\n" then newline(pos + 1) end
          pos = pos + 2
        elseif dec then
          if tonumber(dec) > 255 then err("escape \\" .. dec .. " is out of range") end
          buf[#buf + 1] = string.char(tonumber(dec))
          pos = pos + 1 + #dec
        elseif hex then
          buf[#buf + 1] = string.char(tonumber(hex, 16))
          pos = pos + 4
        elseif uni then
          if #uni > 6 or tonumber(uni, 16) > 0x10FFFF then err("invalid unicode escape") end
          buf[#buf + 1] = utf8_encode(tonumber(uni, 16))
          pos = pos + 4 + #uni
        else
          err("invalid escape '\\" .. e .. "'")
        end
      elseif ch == "{" and q == '"' then
        if #buf > 0 then parts[#parts + 1] = table.concat(buf); buf = {} end
        local el, ec = line, pos - bol + 1
        pos = pos + 1
        local toks = scan(true)
        if #toks == 1 then err("empty {} in string (write \\{ for a literal brace)", el, ec) end
        parts[#parts + 1] = toks
      else
        buf[#buf + 1] = ch
        pos = pos + 1
      end
    end
    if #buf > 0 or #parts == 0 then parts[#parts + 1] = table.concat(buf) end
    return parts
  end

  function scan(nested)
    local toks, depth, nl = {}, 0, true
    local sl, sc = line, pos - bol
    local function push(t, v, l, c)
      toks[#toks + 1] = { t = t, v = v, line = l, col = c, nl = nl }
      nl = false
    end
    while true do
      local ch = src:sub(pos, pos)
      local two = src:sub(pos, pos + 1)
      local l, c = line, pos - bol + 1
      if ch == "" then
        if nested then err("unterminated {} in string", sl, sc) end
        push("eof", "end of file", l, c)
        return toks
      elseif ch == "\n" then
        newline(pos); nl = true; pos = pos + 1
      elseif ch:find("%s") then
        pos = pos + 1
      elseif two == "//" then
        pos = src:find("\n", pos, true) or #src + 1
      elseif two == "/*" then
        local e = src:find("*/", pos + 2, true)
        if not e then err("unterminated comment") end
        for p in src:sub(pos, e):gmatch("()\n") do newline(pos + p - 1); nl = true end
        pos = e + 2
      elseif ch:find("[%a_]") then
        local w = src:match("^[%w_]+", pos)
        pos = pos + #w
        push(KEYWORDS[w] and w or "name", w, l, c)
      elseif ch:find("%d") or src:find("^%.%d", pos) then
        local n = src:match("^0[xX]%x+", pos)
        if not n then
          n = src:match("^%d*", pos)
          if src:find("^%.[^.]", pos + #n) or src:find("^%.$", pos + #n) then
            n = n .. src:match("^%.%d*", pos + #n)
          end
          n = n .. (src:match("^[eE][+-]?%d+", pos + #n) or "")
        end
        if src:find("^[%w_]", pos + #n) then err("malformed number") end
        pos = pos + #n
        push("number", n, l, c)
      elseif ch == '"' or ch == "'" or ch == "`" then
        local parts = quoted(ch)
        if #parts == 1 and type(parts[1]) == "string" then
          push("string", parts[1], l, c)
        else
          push("istring", parts, l, c)
        end
      else
        if nested and ch == "}" and depth == 0 then
          push("eof", "'}'", l, c)
          pos = pos + 1
          return toks
        end
        local op
        for n = 3, 1, -1 do
          local s = src:sub(pos, pos + n - 1)
          if #s == n and OPS[n == 3 and 1 or n == 1 and 3 or 2][s] then op = s; break end
        end
        if two == "~=" then err("unexpected '~=' (use '!=')") end
        if not op then err("unexpected character '" .. ch .. "'") end
        if op == "{" then depth = depth + 1 elseif op == "}" then depth = depth - 1 end
        pos = pos + #op
        push(op, op, l, c)
      end
    end
  end

  return scan(false)
end


local BINARY = {
  ["||"] = { 1, 1 }, ["&&"] = { 2, 2 },
  ["=="] = { 3, 3 }, ["!="] = { 3, 3 }, ["<"] = { 3, 3 }, [">"] = { 3, 3 },
  ["<="] = { 3, 3 }, [">="] = { 3, 3 },
  [".."] = { 9, 8 }, ["+"] = { 10, 10 }, ["-"] = { 10, 10 },
  ["*"] = { 11, 11 }, ["/"] = { 11, 11 }, ["~/"] = { 11, 11 }, ["%"] = { 11, 11 }, ["**"] = { 14, 13 },
}
local UNARY_POWER = 12
local COMPOUND = { ["+="] = "+", ["-="] = "-", ["*="] = "*", ["/="] = "/", ["~/="] = "~/", ["%="] = "%",
  ["..="] = ".." }

local function parse(toks, name, repl)
  local i, tok = 1, toks[1]
  local scope = { vars = {}, globals = {} }
  local fs = { vararg = true }    -- current function
  local nobrace = false           -- in a header, where '{' after a value starts the body
  local dots, calls = 0, 0        -- counters, to see what an expression contains
  local expr, block, func

  local function err(msg, t)
    t = t or tok
    fail(name, t.line, t.col, msg)
  end
  local function describe(t)
    if t.t == "eof" then return t.v end
    if t.t == "istring" or t.t == "string" then return "string" end
    return "'" .. t.v .. "'"
  end
  local function advance() local t = tok; i = i + 1; tok = toks[i]; return t end
  local function accept(t) if tok.t == t then return advance() end end
  local function expect(t, where)
    if tok.t ~= t then
      err(("expected %s%s, got %s"):format(t == "name" and "a name" or "'" .. t .. "'",
        where and " " .. where or "", describe(tok)))
    end
    return advance()
  end
  local function peek(n) return toks[i + n] or toks[#toks] end

  local function push() scope = { vars = {}, globals = {}, up = scope } end
  local function pop() scope = scope.up end
  local function declare(n, kind, global)
    scope.vars[n], scope.globals[n] = kind or "var", global
  end
  local function lookup(n)
    local s = scope
    while s do
      if s.vars[n] then return s.vars[n] end
      s = s.up
    end
  end
  local function check_var(t)
    if LUA_KEYWORDS[t.v] then err("'" .. t.v .. "' is reserved by Lua and can't be a variable name", t) end
    if t.v:find("^__lual") then err("names starting with '__lual' are reserved", t) end
    return t.v
  end
  local function check_global(t)
    local s = scope
    while s and not s.vars[t.v] do s = s.up end
    if s and not s.globals[t.v] and not (repl and not s.up) then
      err("'" .. t.v .. "' is already a local here", t)
    end
  end
  local function var_name(where) return check_var(expect("name", where)) end
  local function field_name()
    if tok.t == "name" or KEYWORDS[tok.t] then return advance().v end
    err("expected a field name, got " .. describe(tok))
  end
  local function method_name()
    local t = tok
    local n = field_name()
    if LUA_KEYWORDS[n] then err("'" .. n .. "' is reserved by Lua and can't be a method name", t) end
    return n
  end
  -- run f with '{' allowed (false) or reserved for a body (true)
  local function braces(reserved, f, ...)
    local old = nobrace
    nobrace = reserved
    local r = f(...)
    nobrace = old
    return r
  end

  local function expr_list()
    local list = { expr() }
    while accept(",") do list[#list + 1] = expr() end
    return list
  end

  local function table_literal()
    local node = { t = "table", line = tok.line, items = {} }
    expect("{")
    while tok.t ~= "}" do
      local item = {}
      if tok.t == "[" then
        advance()
        item.key = expr()
        expect("]"); expect("=")
      elseif (tok.t == "name" or KEYWORDS[tok.t]) and peek(1).t == "=" then
        item.line, item.name = tok.line, advance().v
        advance()
      end
      item.value = expr()
      node.items[#node.items + 1] = item
      if not (accept(",") or accept(";")) then break end
    end
    node.endline = tok.line
    expect("}", "to close the table")
    return node
  end

  local function call_args()
    calls = calls + 1
    if tok.t == "{" then return { braces(false, table_literal) } end
    if tok.t == "string" or tok.t == "istring" then return { expr() } end
    expect("(")
    local args = tok.t == ")" and {} or braces(false, expr_list)
    expect(")", "to close the call")
    return args
  end

  local function starts_args()
    if tok.nl then return false end
    return tok.t == "(" or tok.t == "string" or tok.t == "istring" or (tok.t == "{" and not nobrace)
  end

  local function interpolated()
    local t = advance()
    local node = { t = "istring", line = t.line, parts = {} }
    local si, stok, stoks = i, tok, toks
    for k, part in ipairs(t.v) do
      if type(part) == "string" then
        node.parts[k] = part
      else
        toks, i, tok = part, 1, part[1]
        node.parts[k] = braces(false, expr)
        if tok.t ~= "eof" then err("unexpected " .. describe(tok) .. " in string interpolation") end
      end
    end
    toks, i, tok = stoks, si, stok
    return node
  end

  -- names, fields, calls, etc
  local function suffixed(allow_append)
    local t, node = tok, nil
    if tok.t == "name" then
      advance()
      node = { t = "name", v = check_var(t), line = t.line, tok = t }
    elseif tok.t == "." then
      advance()
      if not lookup("self") then err("'.field' means 'self.field', but there is no 'self' here", t) end
      node = { t = "index", obj = { t = "name", v = "self", line = t.line }, name = field_name(), line = t.line }
    elseif tok.t == "(" then
      advance()
      node = { t = "paren", e = braces(false, expr), line = t.line }
      expect(")")
    elseif tok.t == "string" or tok.t == "istring" then -- "text"->method()
      if tok.t == "string" then
        node = { t = "string", v = advance().v, line = t.line }
      else
        node = interpolated()
      end
      if tok.t ~= "->" then return node end
      node = { t = "paren", e = node, line = t.line }
    else
      err("unexpected " .. describe(tok))
    end
    while true do
      local l = tok.line
      if tok.t == "." and not tok.nl then
        advance()
        node = { t = "index", obj = node, name = field_name(), line = l }
      elseif tok.t == "[" and not tok.nl then
        local open = advance()
        if tok.t == "]" then
          advance()
          if not (allow_append and tok.t == "=") then
            err("'[]' can only be used to append, as in 'list[] = value'", open)
          end
          return { t = "append", obj = node, line = l }
        end
        node = { t = "index", obj = node, key = braces(false, expr), line = l }
        expect("]")
      elseif tok.t == "->" then
        advance()
        local m = method_name()
        if not starts_args() then err("expected arguments after '->" .. m .. "'") end
        node = { t = "mcall", obj = node, name = m, args = call_args(), line = l }
      elseif starts_args() then
        node = { t = "call", obj = node, args = call_args(), line = l }
      else
        return node
      end
    end
  end

  local function simple()
    local t = tok
    if t.t == "number" or t.t == "true" or t.t == "false" or t.t == "nil" then
      advance()
      return { t = t.t == "number" and "number" or "const", v = t.v, line = t.line }
    elseif t.t == "..." then
      advance()
      if not fs.vararg then err("'...' used in a function without '...'", t) end
      dots = dots + 1
      return { t = "dots", line = t.line }
    elseif t.t == "{" then
      return braces(false, table_literal)
    elseif t.t == "fn" then
      advance()
      return func(t.line, {})
    end
    return suffixed()
  end

  local function binary(limit)
    local left
    if tok.t == "!" or tok.t == "-" or tok.t == "#" then
      local t = advance()
      left = { t = "unary", op = t.t, e = binary(UNARY_POWER), line = t.line }
    else
      left = simple()
    end
    local p = BINARY[tok.t]
    while p and p[1] > limit do
      local op = advance()
      left = { t = "binary", op = op.t, a = left, b = binary(p[2]), line = op.line }
      p = BINARY[tok.t]
    end
    return left
  end

  local function coalesce()
    local before = dots
    local a = binary(0)
    if tok.t ~= "??" then return a end
    local l = advance().line
    local node = { t = "coalesce", a = a, b = coalesce(), line = l }
    node.dots = dots > before
    return node
  end

  function expr()
    local before = dots
    local c = coalesce()
    if tok.t ~= "?" then return c end
    local node = { t = "ternary", c = c, line = advance().line }
    node.a = expr()
    expect(":", "in '? :'")
    node.b = expr()
    node.dots = dots > before
    return node
  end


  -- Functions!
  local function named_returns(info)
    local n = 0
    while peek(n).t == "name" do
      local after = peek(n + 1).t
      if after == "{" or after == "=" then return true end
      if after ~= "," or not info.named then return false end
      n = n + 2
    end
    return false
  end

  -- named, method, ownter, owner_node, dot, struct
  function func(line, info)
    local node = { t = "fn", line = line, params = {}, method = info.method }
    local outer, old_nobrace = fs, nobrace
    fs, nobrace = {}, false
    push()
    if info.method then declare("self") end
    local is_param = {}
    expect("(", "to start the parameters")
    while tok.t ~= ")" do
      if accept("...") then
        node.vararg, fs.vararg = true, true
        break
      end
      local p = { line = tok.line, name = var_name() }
      if accept("=") then p.default = expr() end
      declare(p.name)
      is_param[p.name] = true
      node.params[#node.params + 1] = p
      if not accept(",") then break end
    end
    expect(")", "to close the parameters")

    if accept("->") then
      if named_returns(info) then
        local rets, first = {}, tok
        repeat
          local t = tok
          local r = { name = var_name(), line = t.line }
          if accept("=") then r.default = braces(true, expr) end
          if r.name == "self" or is_param[r.name] then
            if r.default then err("'" .. r.name .. "' already has a value here", t) end
            r.existing = true
          end
          r.tok = t
          rets[#rets + 1] = r
        until not accept(",")
        if #rets == 1 and rets[1].name == info.owner and not rets[1].default and (info.struct or info.dot) then
          node.ctor, node.method = info.owner_node, false
          rets = { { name = "self", existing = true } }
          declare("self")
        else
          for _, r in ipairs(rets) do
            if r.name == "self" and not lookup("self") then
              err("'-> self' needs a method (define it with '->')", first)
            elseif not r.existing and lookup(r.name) == "struct" then
              err(("'%s' is a struct; write its constructor as 'fn %s.new() -> %s { }'")
                :format(r.name, r.name, r.name), r.tok)
            end
            if not r.existing then declare(r.name) end
          end
        end
        node.rets = rets
        fs.rets = rets
        node.body = block("to start the function body")
        node.endline = node.body.endline
      else
        -- A one liner
        nobrace = old_nobrace
        node.exprs = info.named and expr_list() or { expr() }
      end
    else
      node.body = block("or '->' after the parameters")
      node.endline = node.body.endline
    end
    pop()
    fs, nobrace = outer, old_nobrace
    return node
  end

  --- Statements 
  local function is_global() return repl and not scope.up end

  local function statements(stop)
    local list = {}
    while accept(";") do end
    while tok.t ~= stop do
      if tok.t == "eof" then err("expected '" .. stop .. "', got " .. tok.v) end
      list[#list + 1] = block(nil, true)
      while accept(";") do end
    end
    return list
  end

  local function loop_body()
    local old = fs.loop
    local loop = {}
    fs.loop = loop
    local body = block("to start the loop body")
    fs.loop = old
    return body, loop
  end

  local function header() return braces(true, expr) end

  local S = {}

  function S.let(node)
    node.names = {}
    repeat
      if node.global then check_global(tok) end
      node.names[#node.names + 1] = var_name()
    until not accept(",")
    if node.global and #node.names == 1 and accept("??=") then
      node.t, node.op, node.value = "update", "??", expr()
      node.target = { t = "name", v = node.names[1], line = node.line }
    elseif node.global and tok.t ~= "=" then
      node.t = "declare"
    elseif accept("=") then
      if accept("try") then
        node.t = "try"
        local t = tok
        node.e = expr()
        if node.e.t ~= "call" and node.e.t ~= "mcall" then err("'try' needs a function call", t) end
      else
        node.values = expr_list()
      end
    end
    for _, n in ipairs(node.names) do declare(n, "var", node.global) end
    node.global = node.global or is_global()
  end

  S["try"] = function(node)
    local t = tok
    node.e = expr()
    if node.e.t ~= "call" and node.e.t ~= "mcall" then err("'try' needs a function call", t) end
  end

  function S.fn(node)
    local first = tok
    local target = { t = "name", v = var_name("after 'fn'"), line = first.line }
    node.t = "fndef"
    if node.global then
      check_global(first)
      if tok.t ~= "(" then err("'global fn' needs a plain name", first) end
    end
    if tok.t == "(" then
      declare(target.v, "var", node.global)
      node.is_local = not (node.global or is_global())
      node.target = target
      node.fn = func(node.line, { named = true })
      return
    end
    local info = { named = true }
    while tok.t == "." or tok.t == "->" do
      info.owner_node, info.owner = target, target.name or target.v
      if advance().t == "->" then
        info.method = true
        target = { t = "index", obj = target, name = method_name(), line = node.line }
        break
      end
      target = { t = "index", obj = target, name = method_name(), line = node.line }
    end
    info.dot = not info.method
    node.target = target
    node.fn = func(node.line, info)
  end

  function S.struct(node)
    if node.global then check_global(tok) end
    node.name = var_name("after 'struct'")
    declare(node.name, "struct", node.global)
    node.global = node.global or is_global()
    node.fields, node.fns = {}, {}
    expect("{", "to start the struct")
    local owner = { t = "name", v = node.name, line = node.line }
    while accept(";") or accept(",") do end
    while tok.t ~= "}" do
      local t = tok
      if accept("fn") then
        local target = { t = "index", obj = owner, name = method_name(), line = t.line }
        node.fns[#node.fns + 1] = { t = "fndef", line = t.line, target = target, fn = func(t.line, {
          named = true, method = true, struct = true, owner = node.name, owner_node = owner }) }
      else
        local f = { line = t.line, name = field_name() }
        if #node.fns > 0 then err("struct fields must come before its functions", t) end
        if accept("=") then
          local outer = fs
          fs = {}
          f.default = expr()
          fs = outer
        end
        node.fields[#node.fields + 1] = f
      end
      while accept(";") or accept(",") do end
    end
    node.endline = tok.line
    expect("}")
  end

  S["if"] = function(node)
    node.arms = { { cond = header(), line = node.line, body = block("after the condition") } }
    while true do
      local l = tok.line
      if tok.t == "elseif" or (tok.t == "else" and peek(1).t == "if") then
        if advance().t == "else" then advance() end
        node.arms[#node.arms + 1] = { cond = header(), line = l, body = block("after the condition") }
      elseif accept("else") then
        node.orelse = block("after 'else'")
        node.orelse.line = l
        break
      else
        break
      end
    end
  end

  S["while"] = function(node)
    node.cond = header()
    node.body, node.loop = loop_body()
  end

  S["for"] = function(node)
    local paren = accept("(")
    push()
    local names = {}
    repeat names[#names + 1] = var_name("in 'for'") until not accept(",")
    node.names = names
    if #names == 1 and accept("=") then
      node.numeric = true
    else
      expect("in", "in 'for'")
    end
    local t = tok
    node.values = braces(not paren, expr_list)
    if node.numeric and (#node.values < 2 or #node.values > 3) then
      err("a counting loop is 'for i = first, last' or 'for i = first, last, step'", t)
    end
    if paren then expect(")", "to close the 'for' header") end
    for _, n in ipairs(names) do declare(n) end
    node.body, node.loop = loop_body()
    pop()
  end

  S["break"] = function(node, t)
    if not fs.loop then err("'break' outside a loop", t) end
    node.loop = fs.loop
    fs.loop.has_break = true
  end

  S["continue"] = function(node, t)
    if not fs.loop then err("'continue' outside a loop", t) end
    fs.loop.has_continue = true
  end

  S["return"] = function(node)
    if tok.nl or tok.t == ";" or tok.t == "}" or tok.t == "eof" then
      node.rets = fs.rets
    else
      node.values = expr_list()
    end
  end

  local function check_target(e, t)
    if e.t == "name" then
      if not lookup(e.v) and not repl then
        err(("'%s' is not declared (use 'let %s = ...', or 'global %s' for a global)"):format(e.v, e.v, e.v), e.tok or t)
      end
    elseif e.t ~= "index" and e.t ~= "append" then
      err("can't assign to this", t)
    end
  end

  local function expression_statement(node)
    local t = tok
    local e = suffixed(true)
    if tok.t == "=" or tok.t == "," then
      check_target(e, t)
      node.t, node.targets = "assign", { e }
      while accept(",") do
        local tt = tok
        local target = suffixed()
        check_target(target, tt)
        node.targets[#node.targets + 1] = target
      end
      expect("=", "in assignment")
      local before = calls
      if e.t == "append" then
        node.t, node.obj, node.value = "append", e.obj, expr()
        node.impure = calls > before
      else
        node.values = expr_list()
      end
    elseif COMPOUND[tok.t] or tok.t == "??=" or tok.t == "++" or tok.t == "--" then
      check_target(e, t)
      local op = advance().t
      node.t, node.target = "update", e
      if op == "++" or op == "--" then
        node.op, node.value = op == "++" and "+" or "-", { t = "number", v = "1", line = node.line }
      else
        node.op, node.value = COMPOUND[op] or "??", expr()
      end
    elseif e.t == "call" or e.t == "mcall" then
      node.t, node.e = "callstat", e
    else
      err("expected a statement, but this is just a value", t)
    end
  end

  -- block(where) parses '{ ... }'; block(nil, true) parses one statement
  function block(where, single)
    if single then
      local t = tok
      local node = { t = t.t, line = t.line }
      local after = peek(1)
      if t.v == "global" and t.t == "name" and not after.nl
        and (after.t == "name" or after.t == "fn" or after.t == "struct") then
        advance()
        node.global = true
        node.t = after.t == "name" and "let" or advance().t
        S[node.t](node, t)
        return node
      end
      if t.t == "{" then
        node.t, node.body = "do", block()
      elseif S[t.t] then
        advance()
        S[t.t](node, t)
      else
        expression_statement(node)
      end
      return node
    end
    local old = nobrace
    nobrace = false
    expect("{", where)
    push()
    local b = { list = statements("}") }
    pop()
    b.endline = tok.line
    advance()
    nobrace = old
    return b
  end

  return statements("eof")
end


-- Emitter
local LUA_OP = { ["||"] = "or", ["&&"] = "and", ["!="] = "~=", ["**"] = "^" }

-- Use local func for integer division since // are comments
local INT = "local function __lual_int(v) "
  .. "return (v < 0 and math.ceil(v) or math.floor(v)) + 0 end; "

local function quote(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    if c == "\n" then return "\\n" end
    if c == '"' or c == "\\" then return "\\" .. c end
    return ("\\%03d"):format(c:byte())
  end) .. '"'
end

-- Statements and tokens come from the right line number 
local function emit(ast)
  local out, line, depth = {}, 1, 0
  local uses_int = false
  local E, block = {}, nil

  local function w(s) out[#out + 1] = s end
  local function at(l)
    if l and l > line then
      local prev = out[#out]
      if prev then out[#out] = prev:gsub(" +$", "") end
      w(("\n"):rep(l - line) .. ("  "):rep(depth))
      line = l
    end
  end
  -- Place themselves (their line is the operator, not their start) 
  local INFIX = set "binary call mcall index ternary coalesce"
  local function e(n, bare)
    if not INFIX[n.t] then at(n.line) end
    E[n.t](n, bare)
  end
  local function list(ns)
    for k, n in ipairs(ns) do
      if k > 1 then w(", ") end
      e(n, true)
    end
  end
  local function wrapped(n) -- parens
    if n.t == "binary" then w("("); e(n); w(")") else e(n) end
  end
  local function logical(n) -- && and || 
    if n.t == "binary" and (n.op == "&&" or n.op == "||") then wrapped(n) else e(n) end
  end
  local function truthy(n)
    return n.t == "number" or n.t == "string" or n.t == "istring" or n.t == "table" or n.t == "fn"
      or (n.t == "const" and n.v == "true") or (n.t == "unary" and n.op == "-" and n.e.t == "number")
  end
  local function inline(n, body) -- evaluate statements inline in an expression 
    w(n.dots and "((function(...) " or "((function() ")
    body()
    w(n.dots and " end)(...))" or " end)())")
  end

  function E.name(n) w(n.v) end
  E.number, E.const = E.name, E.name
  function E.string(n) w(quote(n.v)) end
  function E.dots() w("...") end
  function E.paren(n) w("("); e(n.e, true); w(")") end
  function E.index(n)
    e(n.obj)
    at(n.line)
    if n.key then
      w("["); e(n.key, true); w("]")
    elseif LUA_KEYWORDS[n.name] then
      w('["' .. n.name .. '"]')
    else
      w("." .. n.name)
    end
  end
  function E.call(n) e(n.obj); w("("); list(n.args); w(")") end
  function E.mcall(n) e(n.obj); at(n.line); w(":" .. n.name .. "("); list(n.args); w(")") end
  function E.istring(n, bare)
    bare = bare or #n.parts == 1
    if not bare then w("(") end
    for k, p in ipairs(n.parts) do
      if k > 1 then w(" .. ") end
      if type(p) == "string" then
        w(quote(p))
      else
        local multi = p.t == "call" or p.t == "mcall" or p.t == "dots"
        w(multi and "tostring((" or "tostring("); e(p, true); w(multi and "))" or ")")
      end
    end
    if not bare then w(")") end
  end
  function E.table(n)
    if #n.items == 0 then w("{}") return end
    w("{ ")
    depth = depth + 1
    for k, item in ipairs(n.items) do
      if k > 1 then w(", ") end
      if item.key then
        w("["); e(item.key, true); w("] = ")
      elseif item.name then
        at(item.line)
        w(LUA_KEYWORDS[item.name] and '["' .. item.name .. '"] = ' or item.name .. " = ")
      end
      e(item.value, true)
    end
    depth = depth - 1
    at(n.endline)
    w(" }")
  end
  function E.unary(n)
    w(n.op == "!" and "not " or n.op)
    if n.op == "-" and n.e.t == "unary" then w(" ") end
    e(n.e)
  end
  function E.binary(n)
    local int = n.op == "~/"
    if int then uses_int = true; w("__lual_int(") end
    e(n.a)
    at(n.line)
    w(" " .. (int and "/" or LUA_OP[n.op] or n.op) .. " ")
    e(n.b)
    if int then w(")") end
  end
  function E.ternary(n)
    if truthy(n.a) then
      w("("); logical(n.c); w(" and "); e(n.a); w(" or "); logical(n.b); w(")")
    elseif truthy(n.b) and n.a.line == n.b.line then
      -- c ? a : b  ==  not c and b or a   (b can't be false here)
      w("(not "); wrapped(n.c); w(" and "); e(n.b); w(" or "); logical(n.a); w(")")
    else
      inline(n, function()
        w("if "); e(n.c); w(" then return "); e(n.a); w(" end return "); e(n.b)
      end)
    end
  end
  function E.coalesce(n)
    if n.a.t == "name" and truthy(n.b) then
      w("(" .. n.a.v .. " == nil and "); e(n.b); w(" or " .. n.a.v .. ")")
    else
      inline(n, function()
        w("local __lual_v = "); e(n.a); w("; if __lual_v == nil then return "); e(n.b)
        w(" end return __lual_v")
      end)
    end
  end

  local function return_names(rets)
    w("return ")
    for k, r in ipairs(rets) do w((k > 1 and ", " or "") .. r.name) end
  end

  local function fn_rest(n)
    w("(")
    for k, p in ipairs(n.params) do w((k > 1 and ", " or "") .. p.name) end
    if n.vararg then w(#n.params > 0 and ", ..." or "...") end
    w(") ")
    depth = depth + 1
    if n.ctor then w("local self = "); e(n.ctor); w("({}); ") end
    for _, p in ipairs(n.params) do
      if p.default then
        w("if " .. p.name .. " == nil then " .. p.name .. " = "); e(p.default, true); w(" end; ")
      end
    end
    if n.exprs then
      w("return "); list(n.exprs); w(" ")
    else
      local new, any = {}, false
      for _, r in ipairs(n.rets or {}) do
        if not r.existing then new[#new + 1] = r; any = any or r.default end
      end
      if #new > 0 then
        w("local ")
        for k, r in ipairs(new) do w((k > 1 and ", " or "") .. r.name) end
        if any then
          w(" = ")
          for k, r in ipairs(new) do
            if k > 1 then w(", ") end
            if r.default then e(r.default, true) else w("nil") end
          end
        end
        w("; ")
      end
      local stmts = n.body.list
      local last = stmts[#stmts]
      local falls_off = n.rets and not (last and last.t == "return")
      block(stmts, falls_off)
      depth = depth - 1
      at(n.endline)
      depth = depth + 1
      if falls_off then return_names(n.rets); w(" ") end
    end
    depth = depth - 1
    w("end")
  end
  function E.fn(n) w("function"); fn_rest(n) end

  local function body(b)
    depth = depth + 1
    block(b.list)
    depth = depth - 1
    at(b.endline)
  end

  -- Looping constructs can have a continue statement
  local function loop(n)
    if not n.loop.has_continue then
      w(" do "); body(n.body); w("end")
      return
    end
    n.loop.flag = n.loop.has_break
    w(n.loop.flag and " do local __lual_brk; repeat " or " do repeat ")
    body(n.body)
    w(n.loop.flag and "until true; if __lual_brk then break end end" or "until true end")
  end

  E["do"] = function(n) w("do "); body(n.body); w("end") end
  function E.callstat(n) e(n.e) end
  function E.let(n)
    if n.global then
      w(table.concat(n.names, ", ") .. " = ")
      if n.values then list(n.values) else w("nil") end
      return
    end
    w("local " .. table.concat(n.names, ", "))
    if n.values then w(" = "); list(n.values) end
  end
  E["try"] = function(n)
    local names = n.names
    if not names then
      w("do local __lual_v, __lual_err = "); e(n.e)
      w("; if not __lual_v then return nil, __lual_err end end")
      return
    end
    local temp = n.global and #names == 1
    if temp then w("do local __lual_err; ") end
    w((n.global and "" or "local ") .. table.concat(names, ", "))
    if #names == 1 then w(", __lual_err") end
    w(" = "); e(n.e)
    w("; if not " .. names[1] .. " then return nil, " .. (names[2] or "__lual_err") .. " end")
    if temp then w(" end") end
  end
  function E.fndef(n)
    w(n.is_local and "local function " or "function ")
    if n.fn.method then
      e(n.target.obj); w(":" .. n.target.name)
    else
      e(n.target)
    end
    fn_rest(n.fn)
  end
  function E.struct(n)
    local s = n.name
    w((n.global and "" or "local ") .. s .. " = {}; " .. s .. ".__index = " .. s .. "; ")
    w("setmetatable(" .. s .. ", { __call = function(__lual_c, __lual_s) __lual_s = __lual_s or {}; ")
    depth = depth + 1
    for _, f in ipairs(n.fields) do
      if f.default then
        local field = "__lual_s" .. (LUA_KEYWORDS[f.name] and '["' .. f.name .. '"]' or "." .. f.name)
        at(f.line)
        w("if " .. field .. " == nil then " .. field .. " = "); e(f.default, true); w(" end; ")
      end
    end
    w("return setmetatable(__lual_s, " .. s .. ") end })")
    for _, f in ipairs(n.fns) do
      w("; ")
      at(f.line)
      e(f)
    end
    depth = depth - 1
    at(n.endline)
  end
  E["if"] = function(n)
    for k, arm in ipairs(n.arms) do
      at(arm.line)
      w(k == 1 and "if " or "elseif "); e(arm.cond); w(" then "); body(arm.body)
    end
    if n.orelse then at(n.orelse.line); w("else "); body(n.orelse) end
    w("end")
  end
  E["while"] = function(n) w("while "); e(n.cond); loop(n) end
  E["for"] = function(n)
    w("for " .. table.concat(n.names, ", ") .. (n.numeric and " = " or " in "))
    list(n.values)
    loop(n)
  end
  E["break"] = function(n) w(n.loop.flag and "__lual_brk = true; break" or "break") end
  E["continue"] = function() w("break") end
  E["return"] = function(n)
    if n.values then w("return "); list(n.values)
    elseif n.rets then return_names(n.rets)
    else w("return") end
  end
  function E.assign(n) list(n.targets); w(" = "); list(n.values) end
  function E.append(n)
    if n.obj.t == "name" and not n.impure then
      w(n.obj.v .. "[#" .. n.obj.v .. " + 1] = "); e(n.value, true)
    else -- todo:
      w("do local __lual_t, __lual_v = "); e(n.obj); w(", "); e(n.value, true)
      w("; __lual_t[#__lual_t + 1] = __lual_v end")
    end
  end
  function E.update(n)
    local t = n.target
    local function plain(x) return x.t == "name" or x.t == "number" or x.t == "string" end
    local temp = t.t == "index" and not (t.obj.t == "name" and (not t.key or plain(t.key)))
    if temp then
      w("do local __lual_t"); if t.key then w(", __lual_k") end
      w(" = "); e(t.obj); if t.key then w(", "); e(t.key, true) end
      w("; ")
      t = { t = "index", obj = { t = "name", v = "__lual_t" }, name = t.name,
        key = t.key and { t = "name", v = "__lual_k" } }
    end
    if n.op == "??" then
      w("if "); e(t); w(" == nil then "); e(t); w(" = "); e(n.value, true); w(" end")
    else
      local int = n.op == "~/"
      if int then uses_int = true end
      e(t); w(int and " = __lual_int(" or " = "); e(t)
      w(" " .. (int and "/" or n.op) .. " "); wrapped(n.value)
      if int then w(")") end
    end
    if temp then w(" end") end
  end


  function block(stmts, more)
    for k, s in ipairs(stmts) do
      at(s.line)
      local jump = s.t == "return" or s.t == "break" or s.t == "continue"
      local mid = jump and (more or k < #stmts)
      if mid then w("do ") end
      if s.t ~= "declare" then
        e(s)
        w(mid and " end; " or "; ")
      end
    end
  end

  block(ast)
  if uses_int then table.insert(out, 1, INT) end
  return (table.concat(out):gsub(" +\n", "\n"):gsub(" +$", "")) .. "\n"
end

-- API
-- Returns Lua src, or nil, + a "file:line:col: message" string
function lual.compile(src, name, opts)
  name = name or "lual"
  local ok, res = pcall(function()
    return emit(parse(lex(src, name), name, opts and opts.repl))
  end)
  if ok then return res end
  if type(res) == "table" and res.lual then return nil, res.lual end
  return nil, name .. ": internal compiler error: " .. tostring(res)
end

-- Returns a function, or nil and an error message.
function lual.load(src, name, env, opts)
  name = name or "lual"
  local code, err = lual.compile(src, name, opts)
  if not code then return nil, err end
  if setfenv then -- Lua 5.1, LuaJIT
    local f, e = loadstring(code, "@" .. name)
    if f and env then setfenv(f, env) end
    return f, e
  end
  if env then return load(code, "@" .. name, "t", env) end
  return load(code, "@" .. name, "t")
end

function lual.loadfile(path, env)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local src = f:read("*a")
  f:close()
  if not src then return nil, "can't read " .. path end
  return lual.load(src, path, env)
end

function lual.dofile(path, ...)
  local f, err = lual.loadfile(path)
  if not f then error(err, 0) end
  return f(...)
end

local function searcher(mod)
  local tried = {}
  for template in package.path:gmatch("[^;]+") do
    if template:find("%.lua$") then
      local path = template:gsub("%?", (mod:gsub("%.", "/"):gsub("%%", "%%%%"))) .. "l"
      local f = io.open(path, "rb")
      if f then
        f:close()
        local chunk, err = lual.loadfile(path)
        if not chunk then error(err, 0) end
        return chunk, path
      end
      tried[#tried + 1] = "\n\tno file '" .. path .. "'"
    end
  end
  return table.concat(tried)
end

-- require() finds lual files whereever package.path looks
function lual.install()
  local list = package.searchers or package.loaders
  for _, s in ipairs(list) do if s == searcher then return lual end end
  list[#list + 1] = searcher
  return lual
end

return lual
