-- @lib: threeline
-- @category: export
-- @desc: SQL → 学术三线表文本（LaTeX booktabs / Typst / Unicode / HTML 四风格）；
--        luajit_s('threeline', {'sql': ..., 'style': ...}) 返回成品文本。
--        _duckdb_query 桥取数（普通模式），DESCRIBE 定列序与列型；
--        BIGINT/UBIGINT/HUGEINT 自动 ::VARCHAR 包装取数（桥 int64→double 在 >2^53 丢精度）。
-- @source: original（duckdb-luajit 系列，调研 #2026122707 落地轮）
-- @requires: none（需普通模式——_duckdb_query 桥在 trusted 沙箱下不可用）
-- @license: MIT (duckdb-luajit-libs project)
-- @maturity: tested
-- threeline: SQL -> academic three-line (booktabs) tables, duckdb-luajit lib.
--
-- Entry (scalar, function form — same shape as plot):
--   SELECT luajit_s('threeline', {'sql': 'SELECT ...', 'style': 'latex'});
--   styles: 'latex' (booktabs \toprule/\midrule/\bottomrule, default) |
--           'typst' (#table + table.hline) | 'unicode' (CJK-aware terminal) |
--           'html'  (inline-CSS fragment)
--   opts:   'style' (default 'latex'), 'digits' (float significant digits,
--           default 6), 'null_text' (default '')
-- Column order comes from DESCRIBE (Lua table key order is unstable); column
-- alignment is type-driven (numeric -> right, else left, pandas to_latex
-- convention). Duplicate column names are rejected (bridge row tables are
-- keyed by column name — silent data loss otherwise). Persist via SQL side:
--   COPY (SELECT luajit_s('threeline', {...})) TO 't.tex' (FORMAT CSV, QUOTE '')
--
-- Tests: luajit libs/export/test_threeline.lua   (mocked bridge, offline)
--        duckdb -unsigned < libs/export/test_threeline.sql  (E2E, LOAD abs path)

-- 轻量 JSON 解码（UDF 字符串参数 → 表；duckdb-luajit luajit_s 传字符串）
-- ⚠️ verbatim copy from libs/linalg/linalg.lua — do NOT "simplify" (renaming
-- parse/skipws or tightening the number pattern silently drops keys: 2026-08-20)
local function json_decode(s)
  if type(s) ~= 'string' then return s end
  local pos = 1
  local function skipws()
    while pos <= #s and s:sub(pos, pos):match('%s') do pos = pos + 1 end
  end
  local function parse()
    skipws()
    local c = s:sub(pos, pos)
    if c == '{' then
      pos = pos + 1
      local t = {}
      skipws()
      if s:sub(pos, pos) == '}' then pos = pos + 1 return t end
      while true do
        local k = parse()
        skipws()
        if s:sub(pos, pos) ~= ':' then return nil end
        pos = pos + 1
        t[k] = parse()
        skipws()
        local cc = s:sub(pos, pos)
        if cc == ',' then pos = pos + 1
        elseif cc == '}' then pos = pos + 1 break
        else return nil end
      end
      return t
    elseif c == '[' then
      pos = pos + 1
      local t = {}
      skipws()
      if s:sub(pos, pos) == ']' then pos = pos + 1 return t end
      while true do
        t[#t + 1] = parse()
        skipws()
        local cc = s:sub(pos, pos)
        if cc == ',' then pos = pos + 1
        elseif cc == ']' then pos = pos + 1 break
        else return nil end
      end
      return t
    elseif c == '"' then
      pos = pos + 1
      local out = {}
      while true do
        local ch = s:sub(pos, pos)
        if ch == '"' then pos = pos + 1 break end
        if ch == '\\' then
          local nxt = s:sub(pos + 1, pos + 1)
          if nxt == 'n' then out[#out + 1] = '\n'
          elseif nxt == 't' then out[#out + 1] = '\t'
          elseif nxt == 'r' then out[#out + 1] = '\r'
          elseif nxt == '\\' then out[#out + 1] = '\\'
          elseif nxt == '"' then out[#out + 1] = '"'
          else out[#out + 1] = nxt end
          pos = pos + 1
        else
          out[#out + 1] = ch
        end
        pos = pos + 1
      end
      return table.concat(out)
    elseif c == 't' then pos = pos + 4 return true
    elseif c == 'f' then pos = pos + 5 return false
    elseif c == 'n' then pos = pos + 4 return nil
    else
      local b, e = s:find('[-%d%.eE+]+', pos)
      if not b then return nil end
      local num = tonumber(s:sub(b, e))
      pos = e + 1
      return num
    end
  end
  return parse()
end

-- ── escapes ──────────────────────────────────────────────────────────────
local LATEX_ESC = {
  ['&'] = '\\&', ['%'] = '\\%', ['#'] = '\\#', ['_'] = '\\_', ['$'] = '\\$',
  ['~'] = '\\textasciitilde{}', ['^'] = '\\textasciicircum{}',
  ['\\'] = '\\textbackslash{}',
}
local TYPST_ESC = {
  ['\\'] = '\\\\', ['#'] = '\\#', ['$'] = '\\$', ['['] = '\\[', [']'] = '\\]',
}
local HTML_ESC = {
  ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;',
  ['"'] = '&quot;', ["'"] = '&#39;',
}

local function esc(s, map, pat)
  return (tostring(s):gsub(pat, map))
end

-- ── display width (CJK heuristic: 3/4-byte runes count 2) ────────────────
local function uwidth(s)
  s = tostring(s)
  local w, i, n = 0, 1, #s
  while i <= n do
    local b = s:byte(i)
    if b < 0x80 then w = w + 1; i = i + 1
    elseif b < 0xE0 then w = w + 1; i = i + 2
    elseif b < 0xF0 then w = w + 2; i = i + 3
    else w = w + 2; i = i + 4 end
  end
  return w
end

local function pad(s, width, align)
  local gap = width - uwidth(s)
  if gap < 0 then gap = 0 end
  if align == 'r' then
    return (' '):rep(gap) .. s
  elseif align == 'c' then
    local l = math.floor(gap / 2)
    return (' '):rep(l) .. s .. (' '):rep(gap - l)
  end
  return s .. (' '):rep(gap)
end

-- ── cell text ────────────────────────────────────────────────────────────
local function cell_text(v, digits, null_text)
  if v == nil then return null_text end
  if type(v) == 'number' then
    if v ~= v then return 'NaN' end
    if v == math.floor(v) and math.abs(v) < 1e15 then
      return string.format('%d', v)
    end
    return string.format('%.' .. digits .. 'g', v)
  end
  return tostring(v)
end

-- ── type helpers (from DESCRIBE column_type) ─────────────────────────────
local INT64_TYPES = { BIGINT = true, UBIGINT = true, HUGEINT = true }
local NUMERIC_TYPES = {
  INTEGER = true, BIGINT = true, SMALLINT = true, TINYINT = true,
  UBIGINT = true, UINTEGER = true, USMALLINT = true, UTINYINT = true,
  HUGEINT = true, DOUBLE = true, FLOAT = true, REAL = true,
}
local function is_numeric_type(t)
  t = tostring(t or ''):upper()
  if NUMERIC_TYPES[t] then return true end
  return t:sub(1, 7) == 'DECIMAL'
end

local function quote_ident(name)
  return '"' .. tostring(name):gsub('"', '""') .. '"'
end

-- BIGINT/UBIGINT/HUGEINT columns are re-selected as VARCHAR so the int64
-- value survives the bridge (lua_Number is a double: > 2^53 loses digits).
local function build_display_sql(sql, names, types)
  local items = {}
  for i = 1, #names do
    if INT64_TYPES[tostring(types[i] or ''):upper()] then
      items[i] = quote_ident(names[i]) .. '::VARCHAR AS ' .. quote_ident(names[i])
    else
      items[i] = quote_ident(names[i])
    end
  end
  return 'SELECT ' .. table.concat(items, ', ') .. ' FROM (' .. sql .. ')'
end

-- ── renderers (names/aligns ordered; rows keyed by column name) ──────────
local function render_latex(names, aligns, rows, o)
  local spec = {}
  for i = 1, #names do spec[i] = (aligns[i] == 'r') and 'r' or 'l' end
  local parts = {
    '\\begin{tabular}{' .. table.concat(spec) .. '}',
    '\\toprule',
  }
  local h = {}
  for i = 1, #names do h[i] = esc(names[i], LATEX_ESC, '[&%%#_~^\\$]') end
  parts[#parts + 1] = table.concat(h, ' & ') .. ' \\\\'
  parts[#parts + 1] = '\\midrule'
  for r = 1, #rows do
    local cells = {}
    for i = 1, #names do
      cells[i] = esc(cell_text(rows[r][names[i]], o.digits, o.null_text),
                     LATEX_ESC, '[&%%#_~^\\$]')
    end
    parts[#parts + 1] = table.concat(cells, ' & ') .. ' \\\\'
  end
  parts[#parts + 1] = '\\bottomrule'
  parts[#parts + 1] = '\\end{tabular}'
  return table.concat(parts, '\n')
end

local function render_typst(names, aligns, rows, o)
  local cols = {}
  for i = 1, #names do cols[i] = (aligns[i] == 'r') and 'right' or 'left' end
  local h = {}
  for i = 1, #names do
    h[i] = '[' .. esc(names[i], TYPST_ESC, '[\\#%$%[%]]') .. ']'
  end
  local parts = {
    '#table(',
    '  columns: (' .. table.concat(cols, ', ') .. '),',
    '  stroke: none,',
    '  table.hline(stroke: 1.5pt),',
    '  table.header(' .. table.concat(h, ', ') .. '),',
    '  table.hline(stroke: 0.75pt),',
  }
  for r = 1, #rows do
    for i = 1, #names do
      parts[#parts + 1] = '  [' ..
        esc(cell_text(rows[r][names[i]], o.digits, o.null_text),
            TYPST_ESC, '[\\#%$%[%]]') .. '],'
    end
  end
  parts[#parts + 1] = '  table.hline(stroke: 1.5pt),'
  parts[#parts + 1] = ')'
  return table.concat(parts, '\n')
end

local function render_unicode(names, aligns, rows, o)
  local w, texts = {}, {}
  for i = 1, #names do w[i] = uwidth(names[i]) end
  for r = 1, #rows do
    texts[r] = {}
    for i = 1, #names do
      local t = cell_text(rows[r][names[i]], o.digits, o.null_text)
      texts[r][i] = t
      if uwidth(t) > w[i] then w[i] = uwidth(t) end
    end
  end
  local total = 2
  for i = 1, #w do total = total + w[i] + 2 end
  local hline = string.rep('\u{2500}', math.max(total - 2, 3))
  local parts = { hline }
  local h = {}
  for i = 1, #names do h[i] = pad(names[i], w[i], 'l') end
  parts[#parts + 1] = ' ' .. table.concat(h, '  ')
  parts[#parts + 1] = hline
  for r = 1, #rows do
    local cells = {}
    for i = 1, #names do
      cells[i] = pad(texts[r][i], w[i], aligns[i])
    end
    parts[#parts + 1] = ' ' .. table.concat(cells, '  ')
  end
  parts[#parts + 1] = hline
  return table.concat(parts, '\n')
end

local function render_html(names, aligns, rows, o)
  local th = {}
  for i = 1, #names do
    th[i] = '<th style="text-align:' .. ((aligns[i] == 'r') and 'right' or 'left') .. '">' ..
      esc(names[i], HTML_ESC, '[&<>"\']') .. '</th>'
  end
  local parts = {
    '<table style="border-collapse:collapse;border-top:2px solid #000;border-bottom:2px solid #000">',
    '<thead><tr style="border-bottom:1px solid #000">' .. table.concat(th, '') .. '</tr></thead>',
    '<tbody>',
  }
  for r = 1, #rows do
    local tds = {}
    for i = 1, #names do
      tds[i] = '<td style="padding:2px 8px;text-align:' .. ((aligns[i] == 'r') and 'right' or 'left') .. '">' ..
        esc(cell_text(rows[r][names[i]], o.digits, o.null_text), HTML_ESC, '[&<>"\']') .. '</td>'
    end
    parts[#parts + 1] = '<tr>' .. table.concat(tds, '') .. '</tr>'
  end
  parts[#parts + 1] = '</tbody>'
  parts[#parts + 1] = '</table>'
  return table.concat(parts, '\n')
end

-- ── entry ────────────────────────────────────────────────────────────────
local function run(p)
  if type(p) == 'string' then p = json_decode(p) end
  if type(p) ~= 'table' then
    return 'threeline: need a struct/string arg {sql: "...", style: "latex|typst|unicode|html"}'
  end
  local sql = p.sql or p.query
  if type(sql) ~= 'string' or #sql == 0 then
    return 'threeline: need sql (a query string)'
  end
  if _duckdb_query == nil then
    return 'threeline: _duckdb_query bridge unavailable (needs normal mode, not the trusted sandbox)'
  end
  local style = p.style or 'latex'
  local digits = tonumber(p.digits) or 6
  digits = math.min(17, math.max(1, math.floor(digits)))
  local o = {
    digits = digits,
    null_text = (p.null_text == nil) and '' or tostring(p.null_text),
  }

  local ok, out = pcall(function()
    local cols, err = _duckdb_query('DESCRIBE ' .. sql)
    if not cols then error('DESCRIBE failed: ' .. tostring(err), 0) end
    if type(cols) ~= 'table' or #cols == 0 then
      error('DESCRIBE returned no column rows', 0)
    end
    local names, types, seen = {}, {}, {}
    for i = 1, #cols do
      local n = tostring(cols[i].column_name)
      if seen[n] then
        error('duplicate column name "' .. n ..
          '" — bridge rows are keyed by column name (data would be lost); alias it in SQL',
          0)
      end
      seen[n] = true
      names[#names + 1] = n
      types[#types + 1] = tostring(cols[i].column_type or '')
    end
    local clean = sql:gsub('[%s;]+$', '')
    local display_sql = clean
    for i = 1, #types do
      if INT64_TYPES[types[i]:upper()] then
        display_sql = build_display_sql(clean, names, types)
        break
      end
    end
    local rows, err2 = _duckdb_query(display_sql)
    if not rows then error('query failed: ' .. tostring(err2), 0) end
    local aligns = {}
    for i = 1, #names do aligns[i] = is_numeric_type(types[i]) and 'r' or 'l' end
    if style == 'latex' then return render_latex(names, aligns, rows, o) end
    if style == 'typst' then return render_typst(names, aligns, rows, o) end
    if style == 'unicode' then return render_unicode(names, aligns, rows, o) end
    if style == 'html' then return render_html(names, aligns, rows, o) end
    error('unknown style "' .. tostring(style) .. '" (latex | typst | unicode | html)', 0)
  end)
  if not ok then return 'threeline: ' .. tostring(out) end
  return out
end

return function(p) return run(p) end
