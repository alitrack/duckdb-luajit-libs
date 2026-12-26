-- plot lib E2E（duckdb-luajit 扩展内，锚点 2026-12-26 实测）
-- 运行：duckdb -unsigned < libs/viz/test_plot.sql
-- ⚠️ 字节长度断言用 length(...::BLOB)：length(VARCHAR) 数字符（CJK 每字差 2）
LOAD '/mnt/d/wsl2/luajit/build/release/luajit.duckdb_extension';

SELECT * FROM luajit_module(mode := 'quick_compile', sql_name := 'plot',
  source := 'return dofile(''/mnt/d/wsl2/duckdb-luajit-libs/libs/viz/plot.lua'')');

-- 1. 单序列 line + 中文标题（锚点：4272 字符——length() 数字符；字节长 4284，6 个 CJK 各差 2；
--    ⚠️ 该 duckdb 版本 VARCHAR::BLOB 走 \xAA 转义语义不可用，故锚点用字符数）
SELECT length(luajit_s('plot', {'kind':'line','x':[1,2,3,4,5],'y':[2,4,1,8,16],'title':'锚点line','label':'a'})) = 4272 AS t1_len_ok,
       luajit_s('plot', {'kind':'line','x':[1,2,3,4,5],'y':[2,4,1,8,16],'title':'锚点line','label':'a'}) LIKE '%<svg%' AS t1_is_svg,
       luajit_s('plot', {'kind':'line','x':[1,2,3,4,5],'y':[2,4,1,8,16],'title':'锚点line','label':'a'}) LIKE '%锚点line%' AS t1_cjk;

-- 2. SQL 数据直出（结构断言，数据驱动）
CREATE OR REPLACE TEMP TABLE t AS SELECT i AS x FROM range(1, 51) ti(i);
WITH agg AS (SELECT list(x::DOUBLE) xs, list(sin(x/3.0)) ys FROM t)
SELECT length(luajit_s('plot', {'x': xs, 'y': ys, 'title': 'SQL 直出 sin', 'label': 'sin(i/3)'})) > 4000 AS t2_len_ok,
       luajit_s('plot', {'x': xs, 'y': ys, 'title': 'SQL 直出 sin', 'label': 'sin(i/3)'}) LIKE '%SQL 直出 sin%' AS t2_cjk
FROM agg;

-- 3. 多序列（LIST-of-STRUCT 桥接）
WITH agg AS (SELECT list(x::DOUBLE) xs, list(sin(x/3.0)) s1, list(cos(x/3.0)) s2 FROM t)
SELECT length(luajit_s('plot', {'series': [{'kind':'line','x':xs,'y':s1,'label':'sin'},
                                           {'kind':'scatter','x':xs,'y':s2,'label':'cos'}],
                              'title': '两条曲线'})) > 5000 AS t3_len_ok,
       luajit_s('plot', {'series': [{'kind':'line','x':xs,'y':s1,'label':'sin'},
                                     {'kind':'scatter','x':xs,'y':s2,'label':'cos'}],
                         'title': '两条曲线'}) LIKE '%两条曲线%' AS t3_cjk
FROM agg;

-- 4. hist kind（纯 ASCII：字符数=字节数 5321）
SELECT length(luajit_s('plot', {'kind':'hist','y':[1,1,2,2,2,3,4,5,5,5,6],'label':'d'})) = 5321 AS t4_len_ok;

-- 5. 错误路径（字符串返回不抛错）
SELECT luajit_s('plot', {'title':'x'}) = 'plot: no series (need x/y arrays, or kind=hist with y)' AS t5_no_series,
       luajit_s('plot', {'kind':'line','x':[1,2],'y':[1]}) LIKE 'plot: %same length%' AS t5_len_mismatch;

-- 6. 出图落盘（COPY TO 通道，SQL 侧写文件；CSV 会加尾换行）
COPY (SELECT luajit_s('plot', {'x': [1,2,3,4,5], 'y': [2,4,1,8,16], 'title': 'copy out'})) TO '/tmp/plot_e2e_out.svg' (FORMAT CSV, HEADER FALSE, QUOTE '', DELIMITER ',');
