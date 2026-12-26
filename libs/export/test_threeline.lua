-- test_threeline.lua — offline unit tests with a mocked _duckdb_query bridge.
-- Run: cd libs/export && /mnt/d/wsl2/luajit/third_party/LuaJIT/src/luajit test_threeline.lua
local last_q = {}
local DESCRIBE_ROWS, DATA_ROWS
function _duckdb_query(sql)
  last_q[#last_q + 1] = sql
  if sql:find('no_such', 1, true) then return nil, 'mock: table not found' end
  if sql:sub(1, 8) == 'DESCRIBE' then return DESCRIBE_ROWS end
  return DATA_ROWS
end

local threeline = dofile('threeline.lua')

local fails, total = 0, 0
local function ok(cond, name)
  total = total + 1
  if cond then
    print(('PASS  %s'):format(name))
  else
    fails = fails + 1
    print(('FAIL  %s'):format(name))
  end
end
local function has(s, sub) return type(s) == 'string' and s:find(sub, 1, true) ~= nil end

-- ── 1. latex booktabs structure ─────────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'id', column_type = 'INTEGER' },
  { column_name = 'name', column_type = 'VARCHAR' },
  { column_name = 'score', column_type = 'DOUBLE' },
}
DATA_ROWS = {
  { id = 1, name = 'alpha', score = 3.14 },
  { id = 2, name = 'beta & co', score = 2.718 },
}
local out = threeline({ sql = 'SELECT 1 AS id, 2 AS name, 3.14 AS score' })
ok(has(out, '\\toprule') and has(out, '\\midrule') and has(out, '\\bottomrule'), 'latex: three rules present')
ok(has(out, '\\hline') == false and has(out, '{|') == false, 'latex: no grid (no \\hline, no | spec)')
ok(out:find('\\begin{tabular}{rlr}') ~= nil, 'latex: type-driven spec {rlr}')
ok(has(out, 'beta \\& co'), 'latex: & escaped')
ok(has(out, '3.14') and has(out, '2.718'), 'latex: numeric cells')

-- ── 2. latex escape coverage (% # _ $ ~ ^ \) ────────────────────────
DATA_ROWS = { { id = 1, name = 'a%b#c_d$e~f^g\\h', score = 1 } }
out = threeline({ sql = 'SELECT 1 AS id, 2 AS name, 1 AS score' })
ok(has(out, 'a\\%b\\#c\\_d\\$e') and has(out, '\\textasciitilde{}f\\textasciicircum{}g\\textbackslash{}h'),
  'latex: full escape set')

-- ── 3. unicode CJK + alignment ──────────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = '编号', column_type = 'INTEGER' },
  { column_name = '指标', column_type = 'VARCHAR' },
  { column_name = '得分', column_type = 'DOUBLE' },
}
DATA_ROWS = {
  { ['编号'] = 1, ['指标'] = '销售额', ['得分'] = 3.14 },
  { ['编号'] = 2, ['指标'] = '利润率', ['得分'] = 2.718 },
}
out = threeline({ sql = 'SELECT 1 AS 编号', style = 'unicode' })
local lines = {}
local NL = string.char(10)
for l in out:gmatch('[^' .. NL .. ']+') do lines[#lines + 1] = l end
ok(#lines == 6, 'unicode: 6 lines (3 rules + header + 2 data rows)')
ok(#lines[1] == #lines[3] and #lines[3] == #lines[6], 'unicode: all three hlines same length')
ok(has(out, '销售额') and has(out, '利润率') and has(out, '编号'), 'unicode: CJK cells intact')
local row2 = lines[5]
ok(row2:find('^ +2 ') ~= nil, 'unicode: first col (INTEGER) right-aligned')
ok(row2:find('2%.718$') ~= nil, 'unicode: numeric col right-aligned')

-- ── 4. typst structure ──────────────────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'id', column_type = 'INTEGER' },
  { column_name = 'name', column_type = 'VARCHAR' },
}
DATA_ROWS = { { id = 1, name = 'al#pha' } }
out = threeline({ sql = 'SELECT 1 AS id, 2 AS name', style = 'typst' })
ok(has(out, '#table(') and has(out, 'columns: (right, left)'), 'typst: table + columns')
ok(has(out, 'stroke: none,'), 'typst: strokes off')
ok(out:find('table%.hline') and select(2, out:gsub('table%.hline', '')) == 3, 'typst: exactly 3 hlines')
ok(has(out, 'table.header([id], [name])'), 'typst: header row')
ok(has(out, 'al\\#pha'), 'typst: # escaped')

-- ── 5. html structure ───────────────────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'id', column_type = 'INTEGER' },
  { column_name = 'name', column_type = 'VARCHAR' },
}
DATA_ROWS = { { id = 1, name = 'a<b>&"c"' } }
out = threeline({ sql = 'SELECT 1 AS id, 2 AS name', style = 'html' })
ok(has(out, 'border-top:2px solid #000') and has(out, 'border-bottom:2px solid #000'), 'html: top/bottom 2px')
ok(has(out, '<thead><tr style="border-bottom:1px solid #000">'), 'html: header 1px rule')
ok(has(out, 'a&lt;b&gt;&amp;&quot;c&quot;'), 'html: entities escaped')
ok(has(out, 'text-align:right') and has(out, 'text-align:left'), 'html: type-driven alignment')

-- ── 6. BIGINT auto-cast wrap ────────────────────────────────────────
last_q = {}
DESCRIBE_ROWS = {
  { column_name = 'big', column_type = 'BIGINT' },
  { column_name = 'name', column_type = 'VARCHAR' },
}
DATA_ROWS = { { big = '123456789012345678', name = 'x' } }
out = threeline({ sql = 'SELECT 123456789012345678 AS big, 1 AS name;' })
ok(has(out, '123456789012345678'), 'bigint: exact digits preserved (string passthrough)')
ok(last_q[2] and last_q[2]:find('^SELECT "big"::VARCHAR AS "big", "name" FROM %(SELECT') ~= nil,
  'bigint: display query wraps with ::VARCHAR')
ok(last_q[2]:find(';%s*%)') == nil, 'bigint: trailing semicolon stripped before wrap')

-- no wrap when no int64 columns
last_q = {}
DESCRIBE_ROWS = {
  { column_name = 'a', column_type = 'INTEGER' },
  { column_name = 'b', column_type = 'DOUBLE' },
}
DATA_ROWS = { { a = 1, b = 2 } }
threeline({ sql = 'SELECT 1 AS a, 2 AS b' })
ok(last_q[2] == 'SELECT 1 AS a, 2 AS b', 'no int64: original sql passed through unwrapped')

-- ── 7. duplicate column names rejected ──────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'a', column_type = 'INTEGER' },
  { column_name = 'a', column_type = 'INTEGER' },
}
out = threeline({ sql = 'SELECT 1 AS a, 2 AS a' })
ok(type(out) == 'string' and out:find('^threeline: duplicate column name') ~= nil,
  'dup columns: hard error, no silent loss')

-- ── 8. null_text + digits ───────────────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'x', column_type = 'DOUBLE' },
  { column_name = 'y', column_type = 'DOUBLE' },
}
DATA_ROWS = { { x = 0.000001234, y = nil } }
out = threeline({ sql = 'SELECT 1 AS x', digits = 3, null_text = 'N/A' })
ok(has(out, '1.23e-06'), 'digits=3: 3 significant digits')
ok(has(out, 'N/A'), 'null_text renders NULL cell')
out = threeline({ sql = 'SELECT 1 AS x', digits = 9 })
ok(has(out, '1.234e-06'), 'digits=9: more precision')

-- ── 9. JSON string form self-decode ─────────────────────────────────
DESCRIBE_ROWS = {
  { column_name = 'a', column_type = 'INTEGER' },
}
DATA_ROWS = { { a = 7 } }
out = threeline('{"sql":"SELECT 1 AS a","style":"typst"}')
ok(type(out) == 'string' and has(out, 'table.header([a])'), 'string form: json_decode path works')

-- ── 10. error paths ─────────────────────────────────────────────────
out = threeline({ sql = 'SELECT 1 AS a', style = 'nope' })
ok(out:find('^threeline: unknown style') ~= nil, 'unknown style: prefixed error')
out = threeline({ sql = 'SELECT * FROM no_such' })
ok(out:find('^threeline: DESCRIBE failed') ~= nil, 'bad sql: prefixed error')
out = threeline({})
ok(out:find('^threeline: need sql') ~= nil, 'missing sql: prefixed error')
local saved = _G._duckdb_query
_G._duckdb_query = nil
out = threeline({ sql = 'SELECT 1' })
ok(out:find('^threeline: _duckdb_query bridge unavailable') ~= nil, 'no bridge: explicit mode error')
_G._duckdb_query = saved

print(('\n%d/%d passed'):format(total - fails, total))
os.exit(fails == 0 and 0 or 1)
