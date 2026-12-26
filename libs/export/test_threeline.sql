-- threeline lib E2E（duckdb-luajit 扩展内，2026-12-27 实测）
-- 运行：duckdb -unsigned < libs/export/test_threeline.sql
-- ⚠️ 含反斜杠的断言一律用 strpos：DuckDB LIKE 默认把反斜杠当转义符，易踩
LOAD '/mnt/d/wsl2/luajit/build/release/luajit.duckdb_extension';

SELECT * FROM luajit_module(mode := 'quick_compile', sql_name := 'threeline',
  source := 'return dofile(''/mnt/d/wsl2/duckdb-luajit-libs/libs/export/threeline.lua'')');

-- 1. latex booktabs 结构：三线在、网格不在、转义在、类型驱动对齐（id INTEGER→r）
CREATE OR REPLACE TEMP TABLE tt AS
SELECT luajit_s('threeline', {'sql': 'SELECT 1 AS id, ''alpha'' AS name, 3.14 AS score UNION ALL SELECT 2, ''beta & co'', 2.718'}) AS out;
SELECT strpos(out, '\toprule') > 0 AND strpos(out, '\midrule') > 0 AND strpos(out, '\bottomrule') > 0 AS t1_three_rules,
       strpos(out, '\hline') = 0 AND strpos(out, '{|') = 0 AS t1_no_grid,
       strpos(out, 'beta \& co') > 0 AS t1_esc_amp,
       strpos(out, '\begin{tabular}{rlr}') > 0 AS t1_spec_type_driven,
       strpos(out, '2.718') > 0 AS t1_num
FROM tt;

-- 2. BIGINT > 2^53 精度保持（桥 int64→double 丢精度 → lib 对 BIGINT/UBIGINT/HUGEINT 自动 ::VARCHAR 包装）
SELECT strpos(luajit_s('threeline', {'sql': 'SELECT 123456789012345678 AS big'}), '123456789012345678') > 0 AS t2_bigint_exact;

-- 3. unicode 中文三线表（CJK 双宽对齐）
SELECT strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS 编号, ''销售额'' AS 指标, 3.14 AS 得分 UNION ALL SELECT 2, ''利润率'', 2.718', 'style': 'unicode'}), '销售额') > 0 AS t3_cjk;

-- 4. typst（三 hline + 无默认描边）
SELECT strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS a', 'style': 'typst'}), 'table.hline') > 0
   AND strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS a', 'style': 'typst'}), 'stroke: none') > 0 AS t4_typst;

-- 5. html（对齐全词 right/left + 三线 border）
SELECT strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS a, ''x'' AS b', 'style': 'html'}), 'text-align:right') > 0
   AND strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS a, ''x'' AS b', 'style': 'html'}), 'border-top:2px solid') > 0 AS t5_html;

-- 6. 错误路径（错误串返回，非静默 NULL）
SELECT luajit_s('threeline', {'sql': 'SELECT 1 AS a, 2 AS a'}) LIKE 'threeline: %duplicate%' AS t6_dup,
       luajit_s('threeline', {'sql': 'SELECT * FROM no_such_tbl_xyz'}) LIKE 'threeline: %' AS t6_bad_sql,
       luajit_s('threeline', {'sql': 'SELECT 1 AS a', 'style': 'nope'}) LIKE 'threeline: %unknown style%' AS t6_bad_style;

-- 7. 边界：空结果集（合法空三线表）、digits、null_text
SELECT strpos(luajit_s('threeline', {'sql': 'SELECT 1 AS a WHERE false'}), '\toprule') > 0 AS t7_empty_valid,
       strpos(luajit_s('threeline', {'sql': 'SELECT 0.000001234 AS x', 'digits': 3}), '1.23e-06') > 0 AS t7_digits,
       strpos(luajit_s('threeline', {'sql': 'SELECT NULL AS x, 1 AS y', 'null_text': 'N/A'}), 'N/A') > 0 AS t7_null;

-- 8. JSON 字符串形态（run 自解码）
SELECT strpos(luajit_s('threeline', '{"sql":"SELECT 1 AS a","style":"typst"}'), 'table.header') > 0 AS t8_string_form;

-- 9. 落盘通道（SQL 侧 COPY TO 原样写 .tex）
COPY (SELECT luajit_s('threeline', {'sql': 'SELECT 1 AS id, ''alpha'' AS name UNION ALL SELECT 2, ''beta'''})) TO '/tmp/threeline_e2e.tex' (FORMAT CSV, HEADER FALSE, QUOTE '', DELIMITER ',');
