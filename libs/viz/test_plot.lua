-- plot.lua 单元测试（LuaJIT 直跑；锚点值 2026-12-26 实测生成，禁手算）
-- 运行：cd libs/viz && luajit test_plot.lua   （无 luajit 时用扩展内 LuaJIT CLI）
local plot = dofile("plot.lua")
local passed, failed = 0, 0
local function ok(name, cond)
  if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name) end
end

local x = {1, 2, 3, 4, 5}
local y = {2, 4, 1, 8, 16}

-- 1. line + 中文标题 + label（锚点：4284 字节）
local svg = plot({ kind = "line", x = x, y = y, title = "锚点line", label = "a" })
ok("line_len_4284", #svg == 4284)
ok("line_xml_prefix", svg:sub(1, 38) == '<?xml version="1.0" encoding="UTF-8"?>')
ok("line_has_cjk_title", svg:find("锚点line", 1, true) ~= nil)
ok("line_no_script", svg:find("<script", 1, true) == nil)

-- 2. scatter（锚点：4301）
ok("scatter_len_4301", #plot({ kind = "scatter", x = x, y = y, label = "b" }) == 4301)

-- 3. bar 类别轴（锚点：4590）
local bar = plot({ kind = "bar", x = { "A", "B", "C" }, y = { 3, 5, 2 }, label = "c" })
ok("bar_len_4590", #bar == 4590)
ok("bar_has_A", bar:find(">A<", 1, true) ~= nil)

-- 4. hist 直方图（锚点：5321）
ok("hist_len_5321", #plot({ kind = "hist", y = { 1, 1, 2, 2, 2, 3, 4, 5, 5, 5, 6 }, label = "d" }) == 5321)

-- 5. 多序列（line+scatter，锚点：4915）
local multi = plot({ series = {
  { kind = "line", x = { 1, 2, 3 }, y = { 1, 4, 9 }, label = "s1" },
  { kind = "scatter", x = { 1, 2, 3 }, y = { 9, 4, 1 }, label = "s2" } }, title = "多序列" })
ok("multi_len_4915", #multi == 4915)
ok("multi_has_s1", multi:find("s1", 1, true) ~= nil)
ok("multi_has_s2", multi:find("s2", 1, true) ~= nil)

-- 6. 选项：width=800 + grid/legend 关 + 中文 title/label（锚点：3470）
local o = plot({ kind = "line", x = { 1, 2, 3 }, y = { 4, 5, 6 }, title = "中文T", label = "中文L",
                 width = 800, height = 600, grid = false, legend = false })
ok("opts_len_3470", #o == 3470)
ok("opts_width_800", o:find("800", 1, true) ~= nil)
ok("opts_cjk_title", o:find("中文T", 1, true) ~= nil)
ok("opts_cjk_label", o:find("中文L", 1, true) ~= nil)

-- 7. 错误路径（全字符串返回，不抛 Lua error）
ok("err_no_data", plot({ title = "no data" }) == "plot: no series (need x/y arrays, or kind=hist with y)")
ok("err_string_param", plot("string") == "plot: expected table param")
local e3 = plot({ kind = "line", x = { 1, 2 }, y = { 1 } })
ok("err_len_mismatch_prefix", e3:sub(1, 6) == "plot: ")
ok("err_len_mismatch_msg", e3:find("same length", 1, true) ~= nil)
ok("err_hist_nontable", plot({ kind = "hist", y = "notable" }) == "plot: no series (need x/y arrays, or kind=hist with y)")

-- 8. 入口加固路径（sigil 复审发现的裸抛点，2026-12-26 修复：全字符串返回/安全跳过）
ok("h1_series_str", plot({ series = "abc", x = x, y = y }) == "plot: series must be a list of tables")
ok("h2_title_num", plot({ x = x, y = y, title = 123 }) == "plot: title must be a string")
ok("h3_width_str", plot({ x = x, y = y, width = "800" }) == "plot: width must be a number")
ok("h4_series_mix_renders", plot({ series = { { x = x, y = y }, 42, "s" }, title = "m" }):sub(1, 5) == "<?xml")
ok("h5_series_all_nontable", plot({ series = { 42 } }) == "plot: no series (need x/y arrays, or kind=hist with y)")

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
