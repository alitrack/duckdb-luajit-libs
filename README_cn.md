# duckdb-luajit-libs

DuckDB 的 Lua 库仓库：**一条 SQL 从仓库加载函数/表函数**，无需编译、无需 INSTALL 扩展。

配合 [duckdb-luajit](https://github.com/alitrack/duckdb-luajit) 使用——DuckDB 读不了的
格式（长尾/私有/小众）在这里找 Lua 库，几十行一个，PR 分钟级。

English README: [README.md](README.md)

> **规模（2026-12）**：69 个库（INDEX 口径；vendored 三件：rxi json、pinyin 内嵌
> 词典 17.8 万行、plot=luaplotlib 4.33 单文件 bundle ≈3.2 万行）；手写 Lua 逻辑基线
> 1.16 万行（2026-08 口径未重计）；测试 SQL 1454 行 + oracle 校验 132 行。每个库"真实编译跑通 + 实测输出 + 独立交叉校验 + PoC 证据"。

## 分类

| 目录 | 定位 | 示例 |
|---|---|---|
| `libs/datasource/` | **数据源**——读文件/目录/格式，补 DuckDB 读不了的数据 | dicom（医疗影像）、dirscan（目录元数据）、inv_ofd（数电发票 OFD 解析）、tdx（通达信行情数据） |
| `libs/export/` | **导出**——存储过程式 COPY 导出（query/表 → parquet/csv/json）+ 成品表格文本出口 | export（Lua 里一条 COPY TO）、threeline（SQL → 学术三线表：LaTeX booktabs / Typst / Unicode / HTML） |
| `libs/etl/` | **ETL 流程层**——审计日志、幂等加载校验、错误自愈、SQL 组件化、增量加载、缓慢变化维度、Lance 落地端 | etl（audit/validate/safe/q）、incremental、scd2、to_lance |
| `libs/parser/` | **解析器**——数据结构/文本解析（JSON/JSONPath/YAML/XML/TOML/INI/Markdown/RSS/CSV/HTML/EPUB/日志…） | json（vendored rxi/json.lua）、yaml、xml、tomlini、markdown、jsonpatch、jsonpath、rss、csvdialect、htmlx、epub、zip_list（zip 清单）、unzip（deflate 解压）、id3 |
| `libs/udf/` | **标量函数**——算法/编码/数学/字符串/网络/LLM UDF | base64、crc32、uuid、html_escape、iconv（编码检测/转码/语言检测）、cncheck（身份证/统一社会信用代码/银行卡/手机校验位 + 15→18 位转换）、fuzzy（相似度/距离）、tail_file（增量 tail）、qr（二维码生成）、cidr（网络 CIDR/IPv4/6）、pinyin（中文→拼音，pypinyin 词典 vendored）、llm_extract（LLM 结构化提取）、jev_ask（类型化决策读数：带概率的语义判定） |
| `libs/tooling/` | **工具**——仓库自维护/批量操作 | init（从 INDEX 批量 dofile+注册全部/指定库，离线可用） |
| `libs/network/` | **网络/API**——HTTP/签名/私域 API 数据源 | （规划：signed-api、http 抓取） |
| `libs/ffi/` | **FFI 绑定**——系统 C 库（dcmtk/open62541…）/编译型求解器；**资源生命周期规范**（[README_cn.md](libs/ffi/README_cn.md) 三条铁律 + 已实测坑清单 + [TEMPLATE.lua](libs/ffi/TEMPLATE.lua) 可复制骨架：ffi.gc 创建即绑定/释放顺序/JSON 返回约定；[README.md](libs/ffi/README.md) 英文精简版） | sudoku（C/Rust 版，比 Lua 参考版快 ~7×，[libs/ffi/sudoku](libs/ffi/sudoku/README_cn.md)）；vips（libvips 图像算子，BLOB→BLOB，无外部进程） |
| `libs/mcp/` | **MCP 集成**——DuckDB 作为 MCP server，把 Lua UDF 发布成 tools 给 AI 助手调用 | mcp-server（sudoku_solve 示例） |
| `libs/quality/` | **数据质量**——分布/漂移检测 | psi（PSI/KL/卡方，画像+漂移） |
| `libs/ml/` | **机器学习**——Rust cdylib + FFI 本地训练/推理 | classifier（TF-IDF + softmax 头 + 温度校准 + Clopper-Pearson 阈值推荐） |
| `libs/entity/` | **实体解析**——记录链接管道 | entity（blocking+相似度+连通分量聚类） |
| `libs/privacy/` | **隐私工程**——差分隐私/脱敏/k-匿名/临床日期平移/去标识化效果评估/自由文本 PHI 脱敏/凭据脱敏/可逆还原 | privacy（dp_count/dp_sum/dp_mean、dp_compose/dp_alloc/dp_budget、mask、mask_cn、dateshift、redact_text、redact_secrets、restore_text、kanon、kanon_report） |
| `libs/security/` | **安全**——策略与审计原语 | rbac（Quack RBAC 策略引擎）、audit_chain（链式哈希审计，防篡改） |
| `libs/viz/` | **可视化**——SQL 内直出 matplotlib 风格 SVG 图（纯 Lua，沙箱安全） | plot（vendored luaplotlib bundle：line/scatter/bar/hist + 多序列 + 中文） |

## 库索引

| 库 | 分类 | 说明 | 依赖 |
|---|---|---|---|
| `libs/datasource/dicom.lua` | datasource | DICOM 医疗影像 19 tag（Explicit VR LE） | 无 |
| `libs/datasource/dirscan.lua` | datasource | 目录扫描：文件类型 + EXIF（相机/时间）+ PDF /Info | 无 |
| `libs/export/export.lua` | export | 存储过程式导出：`export({query\|tbl, file, format})` → COPY TO parquet/csv/json | 无（需普通模式，_duckdb_call） |
| `libs/export/threeline.lua` | export | SQL → 学术三线表：`luajit_s('threeline', {'sql':…, 'style':…})` 一条调用返回成品文本，四种风格——**latex**（booktabs `\toprule/\midrule/\bottomrule`，默认）/ **typst**（`#table` + 三道 `table.hline`）/ **unicode**（CJK 双宽对齐终端三线表）/ **html**（内联 CSS 片段）。列序与列型走 `DESCRIBE`（Lua 表键序不稳定）；对齐按列型驱动（数值列右对齐，同 pandas `to_latex` 惯例）；**BIGINT/UBIGINT/HUGEINT 自动 `::VARCHAR` 包装取数**（桥把 int64 push 成 double，>2^53 丢精度——实测 `123456789012345678` 逐位保真）；**重复列名直接报错**（桥行表按列名做键，否则静默丢数）。可选 `digits`（浮点有效位，默认 6）、`null_text`（默认空串）。落盘走 SQL 侧 `COPY (SELECT luajit_s(...)) TO 't.tex' (FORMAT CSV, QUOTE '', DELIMITER ',')`。生态空白：DuckDB 自带 `.mode latex` 是全线网格表、社区注册表 496 个扩展无 booktabs 风格输出件——本库补这个风格位。E2E：33 项 Lua 单测（mock 桥）+ 9 组 DuckDB 断言 + install/COPY 双通道实测 | 无（需普通模式，_duckdb_query） |
| `libs/parser/json.lua` | parser | JSON 解析/编码（[rxi/json.lua](https://github.com/rxi/json.lua)，MIT） | 无 |
| `libs/parser/yaml.lua` | parser | YAML 解析/编码（自包含纯 Lua）——嵌套映射/序列、行内流式、块标量、注释、标量类型；`op=load` YAML→JSON（配 `json_extract`），`op=encode` JSON→YAML。支持子集诚实标注（无锚点/别名/多文档） | 无 |
| `libs/parser/xml.lua` | parser | XML 解析（自包含纯 Lua，xml2js 风格对象化：属性→`@名`、重复子标签→数组、叶子文本→字符串）。`op=load` XML→JSON；`op=find` 简单路径 `//tag/sub`；`op=attr` 取属性；`op=text` 去标签纯文本（保序） | 无 |
| `libs/parser/log.lua` | parser | 日志归一化表函数：自动识别 JSON-lines / nginx access / syslog / epoch / ISO 行 → `line_no\|ts\|level\|msg\|kvs(JSON)`，ts 统一 ISO8601；内联多行或文件路径两用 | 无（读文件需普通模式） |
| `libs/parser/tomlini.lua` | parser | TOML + INI 配置解析→JSON（自包含纯 Lua）：TOML 分组/`[a.b]` 嵌套/点路径 key/行内表 `{}`/行内数组/多行字符串/单引号字面量/注释；INI 分组/`[=:]` 赋值/`;`与`#` 注释/类型嗅探。`op=toml` 或 `op=ini` → JSON，配 `json_extract` 抽取。诚实边界：无 date-time 专门类型/数组表 `[[..]]`/多文档 | 无 |
| `libs/parser/id3.lua` | parser | MP3 ID3v2 标签解析（TIT2/TPE1/TALB/TYER/TRCK/TCON；ISO-8859-1/UTF-16/UTF-8）——表模式：文件列表 → 扁平行 | 无 |
| `libs/parser/markdown.lua` | parser | Markdown 结构提取（自包含纯 Lua）：`toc` 标题树（含 H1–H6 级）、`links` 链接/图片（label/href/title）、`code` 代码块（语言 + 内容，抠出避免被当正文）、`lists` 列表（嵌套 + 有序/无序 + 复选框）、`quotes` 块引用、`stats` 计数、`plain` 去标签纯文本。代码块/行内 code 内的 `#` 不误判为标题 | 无 |
| `libs/parser/jsonpatch.lua` | parser | RFC 6902 JSON Patch（`add`/`remove`/`replace`/`move`/`copy`/`test`）+ RFC 6901 JSON Pointer + 基础 `diff`（自含纯 Lua JSON 编解码）。DuckDB 有内建 `json_merge_patch`（RFC 7386）但无 RFC 6902 操作数组/JSON Pointer，本库补齐。`apply`/`get`/`set`/`test`/`diff`（diff 结果 apply 回原 doc 闭环=目标 doc） | 无 |
| `libs/parser/rss.lua` | parser | RSS 2.0 / RSS 1.0 (RDF) / Atom 1.0 feed 规整为统一 JSON（`detect`/`feed`/`items`/`count`）：items 每条 {title,link,pubDate,description,author,content}，命名空间容忍（dc:creator/content:encoded）、CDATA/实体正确、`file` 参数读盘。DuckDB 无内建 RSS/Atom/XPath | 无 |
| `libs/parser/jsonpath.lua` | parser | RFC 9535 JSONPath 实用子集（自含纯 Lua）：成员/数组索引(0-based/负)/通配 `*`/递归下降 `$..x`/过滤谓词 `[?(@.p op 字面量)]`（`=` `!=` `<` `<=` `>` `>=` + `and` 组合，`@.key` 存在性）。DuckDB `json_extract` 只支持简单路径，不支持通配/递归/过滤。结果按文档顺序（解码保留键序） | 无 |
| `libs/parser/csvdialect.lua` | parser | CSV 方言探测 + 纯 Lua 状态机解析（自含）：`detect`（delimiter `,;tab|` + quote/doublequote/skipinitialspace/`has_header` 启发式）、`parse`（引号内嵌分隔符/双引号转义/多行 → 二维数组）、`rows`/`ncols`；`file` 参数读盘。DuckDB read_csv 采样嗅探对短/多行/分号文件常误判，本库确定性探测 | 无 |
| `libs/parser/htmlx.lua` | parser | HTML→结构化抽取（自含纯 Lua）：`title`、`links`[{href,text}]、`tables`[{rows:[[cell]]}]、`text`（去标签可见纯文本）、`feed`（一次全取）；剔除 head/script/style/注释，大小写不敏感 + 未闭合容错 + void 元素，`file` 参数读盘。配 rss 做内容抽取 | 无 |
| `libs/udf/pinyin.lua` | udf | 中文→拼音（vendored pypinyin 0.55.0 词典 41923 字符 + 47111 词组，单文件 ~5MB 自包含，纯 Lua 零 FFI）：逐字最长词组匹配解多音字语境（"重庆"→chóngqìng、"一丁不识"→yīdīngbùshí）+ 字符表回退；`op` pinyin/join/first，`style` tones/notones，`unknown` ?/keep。ASCII/数字逐字透传，无映射非 ASCII→`?` | 无 |
| `libs/tooling/init.lua` | tooling | 仓库批量注册入口：从本地 INDEX 一次性 dofile+注册全部（`op='all'`）/指定子集（`op='some'`+names）/只列名（`list`/`names`），注册后 `luajit_s('jsonpath',…)` 等直接可调，免逐库 install；离线可用（本地 INDEX）。dofile 失败（FFI 依赖缺失）记 `skipped` 不中断 | 无 |
| `libs/parser/zip_list.lua` | parser | ZIP 中央目录文件清单（文件名\|压缩方法\|压缩大小\|原始大小\|CRC32），无需解压 | 无 |
| `libs/parser/unzip.lua` | parser | ZIP 解压指定文件（FFI 调 zlib raw inflate，windowBits=-15）——OFD/EPUB/DOCX/xlsx 等 zip 容器读取第一步；中央目录提供原始大小 → 一次分配输出缓冲 | zlib（Linux/macOS 内置；Windows zlib1.dll） |
| `libs/parser/epub.lua` | parser | EPUB 电子书解析（自包含，内嵌 zip 中央目录 + raw inflate，逐字移植自 unzip.lua）：`metadata`（title/creators/language/identifier/publisher/date/version/cover_href，命名空间容忍抽 OPF）、`toc`（EPUB2 NCX navPoint / EPUB3 nav type=toc → [{play_order,label,href}]）、`text`（指定 href 章节去标签纯文本，剥离 head/script/style）、`info`（opf_path/version/doc_count）。container.xml 自动定位 OPF | zlib（读文件需普通模式） |
| `libs/datasource/inv_ofd.lua` | datasource | 数电发票（全电发票）OFD 版式解析：`op='meta'` 标量 → CustomDatas JSON（发票号码/金额/税号/开票日期，诺诺/百望生成器写入 OFD.xml），json_extract 直接展开；表函数 → 版面文本行（TextObject Boundary 坐标按 y 聚类成行、行内按 x 排序，购买方/销售方/明细/价税合计全还原）。OFD = zip 容器，deflate 解压内嵌零库依赖；真实发票实测 9 行全还原 | zlib |
| `libs/udf/base64.lua` | udf | Base64 编解码（vendored [iskolbin/lbase64](https://github.com/iskolbin/lbase64) v1.5.3，public domain） | 无 |
| `libs/udf/crc32.lua` | udf | CRC-32 校验和（IEEE 802.3，8 位大写 hex） | LuaJIT bit |
| `libs/udf/uuid.lua` | udf | UUID v4 生成（math.random，非加密级） | LuaJIT bit |
| `libs/udf/html_escape.lua` | udf | HTML 实体转义/反转义 | 无 |
| `libs/udf/iconv.lua` | udf | 字符编码全家桶：`enc_detect`（BOM→UTF-8 严格校验→GB18030/GBK 特征）、`convert`（FFI 调 libc iconv，//IGNORE 语义剔除半个字/孤立字节，E2BIG 不静默截断）、`file`（GBK 等任意编码文件 → UTF-8 临时文件，喂 `read_csv`/`COPY`）、`lang`（ISO 639-1 语言检测：字符区间 15 语言 + 拉丁停用词细分）——read_csv 的 encoding 只支持 utf-8/utf-16/latin-1，中文编码是真空位 | 无（FFI libc iconv：Linux/macOS 内置；Windows 需 libiconv-2.dll，放 PATH 或设 `LUAJIT_ICONV_LIB` 指定路径） |
| `libs/udf/llm_extract.lua` | udf | 把「LLM 结构化信息提取」封装成 SQL 函数——调任意 OpenAI 兼容端点（默认本地 vLLM），schema + few-shot 约束输出 JSON，再交给 `json_extract` 展开。合同/公告/评论/简历批量字段提取、复杂语言识别一把梭；reasoning 模型默认 `enable_thinking=false` 关思考（`p.thinking=true` 开启）；端点可配（`p.endpoint` / 环境变量 `LLM_EXTRACT_ENDPOINT`） | curl CLI |
| `libs/udf/cncheck.lua` | udf | 中国数据校验位算法全家桶（纯 Lua）：`id_card` 身份证 18 位（GB 11643 加权校验位 + X，兼容 15 位抽取）、`id_15to18` 15 位→18 位转换（插 '19' + 重算校验位）、`uscc` 统一社会信用代码 18 位（GB 32100，31 字符集 mod 31）、`bank_card` 银行卡 Luhn（13–19 位）、`phone` 手机号（1[3-9] 段）、`id_extract` 身份证→区划/出生/性别。各返回 `{valid,reason}` JSON，`json_extract` 取 `$.valid` | 无 |
| `libs/udf/fuzzy.lua` | udf | 字符串相似度/距离（纯 Lua，**UTF-8 代码点感知**）：`lev` 编辑距离、`normlev` 归一化、`jaro`/`jw` Jaro-Winkler、`sim` 选指标、`simrank` 候选列表打分降序（记录链接/姓名匹配/去重核心）。中文按 1 个代码点处理（避免字节级退化：王小明 vs 王小民 字节级 jw=1.0，代码点级=0.8889）；JW 前缀上限 4（经典） | 无 |
| `libs/udf/tail_file.lua` | udf | 增量日志/文件 tail（纯 Lua，无状态偏移状态机）：`tail` 从上次字节偏移续读新增行 → `{offset,count,lines}`（未完结行暂吐、下次补全；文件截断/重建自动重置 offset；`max` 限制条数）。DuckDB 无内建增量读，配合应用存回的 offset 做轮询消费 | 无（读文件需普通模式） |
| `libs/udf/qr.lua` | udf | QR 码生成（纯 Lua，自包含，无 FFI）：`matrix`（模块二维数组 1=黑）、`svg`（可扫 SVG）、`ascii`（终端预览）、`info`（version/size/ec/mask）、`codewords`（数据+Reed-Solomon 码字 hex）。Byte 模式（任意 UTF-8）、EC 级别 L/M/Q/H、自动选 mask（penalty 最小）。**正确性经 python-qrcode 独立实现交叉校验：codewords 逐字节 IDENTICAL**（见 qr_verify.py） | 无 |
| `libs/udf/cidr.lua` | udf | 网络 CIDR / IP 工具（纯 Lua，自包含）：`version`/`ip2int`/`int2ip`/`in_cidr`（成员判定）/`cidr_info`（network/broadcast/prefix/size/mask）/`classify`（public/private/loopback/link-local/multicast…）/`net`/`broadcast`。IPv4(32 位)+IPv6(128 位按 8×16 位 hextet)。DuckDB 无内建 CIDR/IPv4/IPv6 函数。**正确性经 Python ipaddress 独立交叉校验 140/141**（唯一差异=Python 对 1:2:3:4:5:6:7:8 的 is_reserved 误判） | 无 |
| `libs/udf/jev_ask.lua` | udf | **类型化决策读出头接成 SQL 函数**——`state` + 查询时定义的问题（`choice`/`score`/`noul`）→ 返回**声明选项集上的概率分布**（读答案位之后那一个 token 的 top-k logprobs）。一次前向、零 token 生成、答案结构上不可能落在声明选项集之外。展开交给 DuckDB 原生 `json_extract`（配套宏见 `libs/udf/jev_ask_macros.sql`）：阈值门控 / `GROUP BY` 分档 / 当特征 / 决策台账。与 `llm_extract` 的分工：那个是**生成式**（要 parse、不确定靠猜），这个是**读数式**（一个能 `WHERE` 的列）。失败返回 `error: <msg>` 字符串而非静默 NULL（扩展会把 Lua `error()` 吞成 NULL），管道里用 `jev_ok(raw)` 断言 | curl CLI + 一个跑着的 jev 型决策服务 |
| `libs/mcp/` (mcp-server.sql + sudoku.lua) | mcp | DuckDB 作为 MCP server 暴露 Lua UDF 给 AI（duckdb_mcp + luajit 合体） | duckdb_mcp 扩展 |
| `libs/mcp/sudoku.lua` | mcp | 数独求解器（81 位题面 → 解，锚点验证）——模块表库：install 后 compile 包装成 UDF | 无 |
| `libs/ffi/vips.lua` | ffi | **libvips 图像算子变成 SQL 标量函数**（LuaJIT FFI，零 C、零代码生成——全部只需 10 行 `ffi.cdef`）。BLOB 进 BLOB 出（`luajit_blob`），无临时文件、无外部进程、不引 Python 运行时。op：`probe`（库版本/可用性）、`info`（blob 的宽高/通道/像素格式）、`thumb`（`{'op':'thumb','data':blob,'width':256,'suffix':'.webp[Q=75]'}` → 编码后的字节；格式选项走 vips 的 suffix 串，因此完全不需要 GObject/GValue 内省）、`transcode`（只转格式、尺寸不变）、`sniff`（按字节流识别 loader 类名，不解像素）。失败一律返回 `error: ...` 字符串，绝不静默 NULL；libvips 缺席时返回显式错误而不是崩溃（按 `VIPS_LIB` → `LD_LIBRARY_PATH` → 系统库 顺序探测）。**实测（WSL 8 核）**：200 张 4000×3000 JPEG → 256px webp = **3.03 s（15.1 ms/张）**，输出与同版本 libvips 上的 pyvips 3.2.0 **逐字节一致**（合计 72,400 B）；单张解码+缩略+编码 11.97 ms / 334 B；相比每张起一次 `vips` CLI 进程（28.3 ms/次）省约 30×。诚实边界：它不比 pyvips 快——一次大计算两边都只是调同一个 libvips 内核 | libvips.so.42（系统/conda-forge；`VIPS_LIB` 可覆盖） |
| `libs/ffi/sudoku/` (sudoku_solve.c/.rs + README) | ffi | 同求解器的 C/Rust 版，LuaJIT FFI（`ffi.load`）调用，比 Lua 参考版快 ~7×——源码非 INDEX 可装库；编译 .so 后按路径加载 | gcc/rustc（构建时） |
| `libs/udf/fun.lua` | fun | 函数式原语库，vendored 自 luafun/luafun（MIT/X11，上游单文件逐字节收录于 `vendored/luafun/fun.lua`）：50+ 原语（`map`/`filter`/`reduce`/`foldl`/`take`/`drop`/`zip`/`partition`/`uniq`/`flatten`/`all`/`any`/`index`/…）。为 LuaJIT trace JIT 设计——map/filter/reduce 链折叠成单个无 CALL 的机器循环。模块表库：install 后 `_G['luafun']` 即上游模块表（其它 lib 可复用）；`fun(...)` UDF（struct 参数、JSON 输出）：`op='chain'/'arr'` 物化惰性 Sequence（`seq='range'`+a[,b] 或 LIST 输入；`steps=[{f:'map'/'filter'/'take'/'drop', p:…}]`，map/filter 传含 x 的表达式串、take/drop 传数字）、`op='reduce'`（`expr` 含 a,b）、`jit='on'/'off'` 探针、`bench='A'/'B'` 内置微基准。**⚠️ 惰性模型**：上游原语返回惰性 Sequence，必须用库自己的 `each`/`reduce`/`length` 消费，裸 `for x in seq` 会报错。**实测（n=1M，filter偶数+平方+求和同语义）**：JIT 关 手循环 20.3ms vs 链 307.3ms；JIT 开 手循环 11.9ms vs 链 **10.5ms**（链比手写快 1.13×，JIT 卖点实测坐实）。上游 README 笔误已注明：sum(x², 1..100)=338350 非 328350 | 无 |
| `libs/etl/etl.lua` | etl | ETL 流程层：审计日志（`etl.log`/`etl.run`）、幂等加载校验（`etl.validate`）、错误自愈（`etl.safe`/`etl.insert_auto`）、SQL 组件化（`etl.q`/`etl.query`）——需普通模式（非 trusted）用 `_duckdb_call`/`_duckdb_query` | 无 |
| `libs/etl/incremental.lua` | incremental | 增量加载：水位游标（`etl_watermark` 表），`ts`/`id`/`ts_id` 三种游标模式，只加载新行，返回 JSON（`loaded`/`last_ts`/`last_id`）——需普通模式 | 无 |
| `libs/etl/scd2.lua` | scd2 | 缓慢变化维度类型 2：属性指纹（md5）对比，自动建表（`_valid_from`/`_valid_to`/`_is_current`/`_version`），关闭旧版本 + 插入新版本，幂等——需普通模式 | 无 |
| `libs/etl/to_lance.lua` | to_lance | 增量加载的 Lance 落地端：与 incremental 同构（同水位表/`ts`/`id`/`ts_id` 三游标），target 是 Lance 数据集——首跑 `COPY Create`、后续 `COPY APPEND`，每次写发布新 dataset version；读回走官方 lance 扩展（`lance_vector_search` 等直接可用）。需 lance_conversion 扩展 + 普通模式。⚠️ lance 与 lance_conversion 不能同会话 LOAD（CopyFunction 重名），写读分离。E2E：`libs/etl/test_to_lance.sql`（create 1000 → append 200 → noop 0，读回 1200 全对） | lance_conversion 扩展 |
| `libs/datasource/tdx.lua` | datasource | 通达信（TDX）股票行情数据：.lc1/.lc5/.day 格式解析，32字节/记录，小端序。**错误可见化**：路径错/文件缺失/扩展名非 .lc1/.lc5/.day/大小非 32 倍数 → 一行 `ERR: <原因> @ <path>`（字段2-7 为 0，`::FLOAT` 可转）+ 全部失败时首行 `0/N files parsed` 汇总，聚合得 NULL 时 select * 即可看到原因。**WSL**：路径用 `/mnt/d/...`（正斜杠），不能用 `D:\\...`。**说明**：扩展表函数曾有一个并行 0 行 bug（按名调用只在注册线程的 TLS Lua state 里解析到 lib，worker 线程拿不到 global 就误把名字当 inline source 编译成 nil → 0 行）——**已在 C 扩展修复**（tbt_init 现在会回退到共享源表）。若在用未修复的旧扩展二进制，可 `set threads=1;` 绕过（只是掩盖 bug，不是修复） | 无（ffi） |
| `libs/quality/psi.lua` | quality | 数据漂移检测（纯 Lua 自包含）：`psi`（Population Stability Index，占比/自动分箱/显式边界三模式）、`kl`（KL 散度 nats）、`chi2`、`report`（{psi,kl,chi2,verdict,bins,n} JSON，verdict=no/moderate/significant-drift 阈值 0.1/0.25）。空箱 0.0001 钳制（业界惯例）；常量列/单值分布兜底为 0。配 dq/etl.validate 做质量门禁 | 无 |
| `libs/ml/classifier.lua` | ml | jimothy 模式文本分类器（Rust cdylib FFI 内核 + 薄 Lua 绑定）：`train`（中英混合 bigam 分词 + TF-IDF + 线性 softmax 头，full-batch Adam，L2 网格 {1e-3..0}；自动或显式校准切分；校准集上做温度缩放；`out:` 落盘自包含模型 JSON）、`predict`（批量文本 → label+probability+probs，可选 `threshold` 门控 → `accepted`）、`evaluate`（accuracy + 每类 P/R + 混淆矩阵）。report 自带 Clopper-Pearson 精确二项下界阈值网格（13 档，只推荐不强制——校准集太小返回 `insufficient_data`，与 jimothy 同款诚实）。错误一律 `{"status":"Error","message":...}` JSON。需 `libclassifier_capi.so` 在 `~/.duckdb/luajit-libs/` 或 `LD_LIBRARY_PATH`（源码 `/mnt/d/wsl2/classifier_capi`，`cargo build --offline --release`） | libclassifier_capi.so |
| `libs/entity/entity.lua` | entity | 实体解析管道（纯 Lua 自包含，UTF-8 代码点级）：`block`（soundex/first3/ngram/norm 四类 blocking 键，中英文通用）、`match`（Jaro-Winkler p=0.25 与 fuzzy lib 同口径、jaro、lev）、`resolve`（blocking → 多字段加权打分 → 超阈值连边 → union-find 连通分量 → canonical；records 表模式 Lua 直调 / 并行数组模式 SQL 侧传多列 LIST——扩展 LIST-of-STRUCT 桥接暂未支持）。诚实边界：soundex 仅英文；blocking 漏键即漏配对，生产多键并联；全内存实现万级以内 | 无 |
| `libs/privacy/privacy.lua` | privacy | 隐私工程原语（纯 Lua 自包含）：`dp_count`/`dp_sum`/`dp_mean`（ε-差分隐私，Laplace 机制，顺序组合线性预算；Park-Miller LCG Schrage 法——double 精确无 2^53 溢出，seed 可复现）、`laplace`（机制暴露）、`mask`（hash 盐化 FNV-1a(mul32 精确回绕)/star/bin 泛化/suppress/rand 确定性替换）、**`mask_cn`（CN 合规脱敏规则库：身份证前 6 后 4 / 手机号前 3 后 4 / 银行卡前 6（BIN）后 4 / 姓名保留姓（复姓识别）/ 邮箱保留首字符+域名；`kind:'auto'` 自识别；`mode:'star'` 格式保持、`'hash'` 确定性指纹可作外键、`'birth'` 身份证生日泛化到年；识别失败 fail-closed 退通用 star）**、**`dateshift`/`dateoffset`（临床 MIMIC 式日期平移：偏移 = FNV-1a(key) mod (2·days+1) − days 只依赖 subject 键 → 同 subject 恒定偏移，住院时长/事件间隔逐位不变，绝对日期不可反推；Howard Hinnant civil-days 纯整数，闰年精确——实测 2,055 例覆盖 1900–2200 全区间（含全部闰日）与 Python datetime 逐例一致；DuckDB 端 12 项断言全过：零泄漏、外键哈希连接行数不变、同 subject 偏移漂移 0、|偏移| ≤ days、住院时长与相对窗口平移前后集合相等）**、`kanon`（k-匿名 Mondrian 简化：等权范围分裂 + 区间/前缀泛化）、**`kanon_report`（GB/T 42460 去标识化效果评估报告：等价类内 distinct-l 与 entropy-l（判据 H ≥ log₂l）、t-closeness（分类属性用总变差 TV；`ordered:true` 且敏感属性为数值时用归一化 1-D EMD（Wasserstein-1），非数值则诚实回退 TV）、抑制率、按组大小加权的简化 ILA 泛化损失（数值维度取跨度比、分类维度取组内离散度）；输出 k/l/t 三项判定 + 显式 `violations` 清单，且报告里的聚合字段在 CI 中会由其自带分组明细再聚合一遍做独立交叉校验）**、**`dp_compose`（组合界：basic 精确 Σε；Dwork-Roth 强组合界 Σεᵢ(e^εᵢ−1) + √(2·ln(1/δ′)·Σεᵢ²)）**、**`dp_alloc`（把总 ε 预算切给 n 个计划查询：basic 均分，或二分求强组合界下的最大均匀 ε；例：预算 1.0、n=100、δ′=1e-5 → 单查询 ε 从 0.01 提到 0.019998）**、**`dp_budget`（单步 ε 台账门禁：传 `ledger` 历史消耗数组和/或标量 `spent`，返回 allow/deny 与消耗前/后、余额前/后；超预算 reason='budget_exceeded'；`composition:'advanced'` 时按强组合界判定，故 100 笔 ε=0.01 记为 0.4899 而非 1.0——并如实报出小 n 时强组合界反而更松的情形）**、**`redact_text`（自由文本 PHI 占位符式脱敏，MIMIC `[**Name1**]` 风格：规则表驱动 + 调用方字典；覆盖邮箱、URL、IPv4（逐八位组校验）、日期四形态（`-`/`/`/`.`/`年月日`，校验月日合法）、身份证（15/18/17+X）、手机（`1[3-9]` + 9 位）、银行卡（16–19 位），以及未分类长数字串的保守兜底（≥ `num_min`，默认 9 位，故临床短数字不动）；字典按**字典顺序**编号而非行内首现序 ⇒ 同一人跨行恒得同一编号（稳定假名）；给了 `key` 则日期按与 `dateshift` 完全相同的偏移平移（默认盐一致），结构化列与自由文本共用同一时间轴，未给 `key` 则置 `[**DATE**]`；幂等；返回逐规则计数，并带一句诚实声明——规则驱动只覆盖列出的模式，未匹配的自由文本不保证无 PHI）**、**`redact_secrets`（机器侧凭据/拓扑脱敏，redact_text 管 PII/PHI、本 op 管机器侧敏感物——表驱动厂商凭据形态：GitHub `ghp_/gho_/…`、`github_pat_`、Google `AIza`、阿里云 `LTAI`、腾讯云 `AKID`、AWS `AKIA/ASIA`、Slack `xox[baprs]`、Stripe `sk_live_/sk_test_`、飞书 `cli_`、钉钉 `ding`、OpenAI `sk-`、Azure `ah-`、JWT（`eyJ` 三段），外加 Bearer token 值、连接串密码（`scheme://user:***@host` 只掩密码段）、统一社会信用代码 USCC（GB 32100-2015 MOD31 校验位压误报）、内网 IPv4（10/172.16-31/192.168/169.254/CGNAT 100.64-127）；占位符风格与词边界纪律同 redact_text，版本号（`v2.0.1.0`）、五段编号、包名不误掩；`p.extra` 收调用方自研 token 前缀；诚实 `note` 声明未收录形态需 `extra` 补）**、**`restore_text`（redact_text 的可逆对称 op——传脱敏文本 + redact_text 返回的 `map`，字典占位符还原回原文；key/日期平移占位符按同一 `key`+`days` 回移；**无可还原来源的占位符在输出里原样可见并计入 `unresolved`——visible-failure 契约，绝不静默吞掉漏掉的映射，与 maskit 同纪律**）** | 无 |
| `libs/security/rbac.lua` | security | **Quack RBAC 策略引擎，v4**——quackhole / DuckDB-Quack P2P 共享的授权后端。挂 `quack_authentication_function`/`quack_authorization_function`：authn 把 bearer token → 用户（校验 sid，且**绝不覆盖**已有会话映射——防 SID 劫持）；authz 逐查询裁决。v4 在查询*文本*上（大小写不敏感、词边界）强制：(1) **全目录 default-deny**——引用的每个表/视图都必须有授权（v3 版此条整体空转：catalog_names() 过滤了不存在的 table_schema/table_name 列，_duckdb_query 坏列名返回 nil 不抛错，集合为空，实际只剩 protected 清单在生效；v4 修正列名，文件库 database_name=文件名、内存库=memory、排除 system/temp）；(2) **视图→传递基表展开**——包裹受控表的视图（含嵌套）按其定义 SELECT 的基表集合逐表查权限，视图不再是免费通道（环安全；纯常量视图→空集→fail-closed）；(3) **文件/外部读取函数黑名单**——read_parquet/csv/json/ndjson/text/blob、*_scan、st_*、sqlite_scan/attach、iceberg_*、httpfs 任意位置出现即拒（它们读表世界之外的文件 = P2P 部署下的服务器文件系统，可读到原始数据甚至策略源码本身）；(4) **sqlite/系统元数据**——sqlite_master/sqlite_schema/sqlite_temp_master/information_schema/pg_catalog/duckdb_catalog 及全部 RBAC 元数据表恒拒。另有写语句 default-deny（allow_write=false）、WITH 注入防护（strict_write）、堆叠语句/EXPLAIN ANALYZE 副作用拦截、幂等 setup。回归 28/28（libs/security/test_rbac.py，runner 非 Lua chunk，不进 INDEX）。诚实边界：文本匹配非解析器——字符串字面量/注释含受控名 = *误拒*（绝非绕过）；标量/表**宏体**不展开（仅可见名检查）；这两条或行级策略是迁移 C++ plan 级（OptimizerExtension）执行器的判据——对半可信、表级消费者，文本钩子仍是维护成本最低的天花板。 | `_duckdb_query`（普通模式） |
| `libs/security/audit_chain.lua` | security | 链式哈希审计（防篡改审计日志；纯 Lua + DuckDB 内建，零新依赖）：`setup` 建表 `<t>(seq BIGINT, ts VARCHAR, prev_hash, hash, actor, action, scope, scope_hash, payload, outcome)`；`append` 写入一条记录，`hash = sha256(concat_ws('|', prev_hash, CAST(seq AS VARCHAR), ts, actor, action, scope, scope_hash, payload, outcome))`，`prev_hash` = 上一行 hash（创世行为空串）；`verify` **一条 SQL 同时复算每行 hash 与链指针**（对存储列求 `sha256(...)` + `lag(hash) OVER (ORDER BY seq)`），返回 `{ok, n, first_bad, reason}`，`reason = hash_mismatch | chain_break`；另有 `head`、`logs`、`scope_hash`（对授权范围求稳定指纹——与 dataapp 的 `paramsHash` 同一角色）、`status`。PoC 7/7：干净链 `ok:true`；改一条历史 `payload` → `first_bad=2 hash_mismatch`；还原 → 又 `ok:true`；只改链指针 → `first_bad=3`；**删中间行 → `first_bad=3 chain_break`**；删**尾部**行 → `ok:true`（链本身看不见截断，须把 `n` 与外部台账对账）。规范串写在库头，任何语言都能独立复算；测试里三行 hash 用**纯 SQL、不经 Lua** 重算全部 `match_sql = true`。诚实边界：它保证记录「事后可验证未被改动」，**不保证写入当时不可伪造**——持有写权限者可重算整条链（要闭环需配 rbac 的 `allow_write=false`） | `_duckdb_query`（普通模式）+ 内建 `sha256()` |
| `libs/viz/plot.lua` | viz | **matplotlib 风格 SVG 出图（纯 Lua vendored bundle）**。上游 [numeric-lua/luaplotlib](https://github.com/numeric-lua/luaplotlib) 4.33.0（BSD-3，见 plot.LICENSE），16 个模块打包成单文件（1.28MB/32,056 行，机器 bundle 勿手改），require 覆写 + 惰性加载 + 原始 require 兜底。入口：`luajit_s('plot', {'kind':'line','x':[..],'y':[..],'title':..,'label':..})` 或 `{'series':[{kind,x,y,label}..],'title':..}`；kind=line（默认）/scatter/bar/hist；可选 title/xlabel/ylabel/width/height/grid/legend。返回 **SVG 字符串**（to_svg 纯内存路径，无 io，沙箱安全），落盘走 SQL 侧 `COPY (SELECT luajit_s('plot',...)) TO 'x.svg'`。上游能力远超入口四种（polar/3D/contour/quiver/streamplot/violin/boxplot/pie/subplots/twinx/日期轴/对数轴…），入口按需扩。**实测**：上游全量 1,219 测试在 LuaJIT 2.1 下 0.45s 全绿；DuckDB E2E 覆盖 quick_compile 与 install 双路径、SQL 数据直出、多序列 LIST-of-STRUCT、中文、错误路径（全字符串返回不抛 Lua error）。诚实边界：单图字节长度稳定但 clipPath id 含内存地址（跨进程字节级内容微异，golden-file 式比对不可用）；save*/PNG 需 io/外部工具（rsvg-convert）不在沙箱路径——**勿绕过入口直 require luaplotlib.export（该模块含 os.execute）**；SVG 不内嵌字体，渲染依赖查看器字体栈（中文在浏览器正常显示）；hist 对含 nil 洞的输入静默丢点、非 UTF-8 字符串标题原样透传、未知 kind 静默按 line（均为上游行为） | 无 |

### 增量加载 × DuckLake 数据湖（实测组合）

增量加载天然配数据湖：**incremental 管水位**（读哪些新行），**DuckLake 管存储/快照/CDC**（写哪、时间旅行、变更流）。`incremental.run` 的目标表直接指 DuckLake 表，**零代码修改**——实测（DuckDB v1.5.5 + ducklake 扩展 + incremental 8171577）：

```sql
LOAD ducklake;
ATTACH 'ducklake:meta.ducklake' AS dl (DATA_PATH 'data/');
CREATE TABLE dl.orders(id BIGINT, ts TIMESTAMP, amount DOUBLE);

SELECT incr_run({'op':'run', 'target':'dl.orders', 'source':'src_orders', 'ts_col':'ts', 'mode':'ts'});
-- → {"loaded":3,...} 首次全量；再跑只增量 → {"loaded":2,...}

-- 白赚三件套：
-- 1. 时间旅行
FROM dl.orders AT (VERSION => 2);   -- 首载快照 3 行
-- 2. 变更数据流（CDC，供下游消费）
FROM dl.table_changes('orders', 1, 2);  -- snapshot_id / rowid / change_type / 行
-- 3. 数据落 parquet（可被 Spark/Polars 读）；小变更自动 Data Inlining 进 metadata 库，不写小文件
```

分工哲学不变：Lua 只做它擅长的（游标/水位 SQL 逻辑），存储引擎交给 DuckLake。

## 一条 SQL 安装协议（v0.31+ 推荐：`install` / `list_remote`）

duckdb-luajit **v0.31 起内置包管理**——`luajit_module` 新增 `install` / `list_remote` 模式，从本仓库按 INDEX 拉库、缓存到 `~/.duckdb/luajit-libs/`、自动注册，免手写拉取 SQL：

```sql
LOAD 'luajit';

-- 0. 看仓库里有哪些库（INDEX 协议，自动缓存）
SELECT * FROM luajit_module(mode := 'list_remote');
-- → available libs: dicom / dirscan / export / json / base64 / crc32 / uuid / html_escape / iconv / llm_extract / zip_list / unzip / inv_ofd / incremental / scd2 / to_lance / tdx / psi / entity / privacy / plot / threeline

-- 1. 一条 SQL 装库并注册（标量 UDF 直接可调用）
SELECT * FROM luajit_module(mode := 'install', sql_name := 'base64');
-- → installed 'base64' (UDF) — cached at ~/.duckdb/luajit-libs/base64.lua

-- 2. 立即使用（注册名直调，免传源码）
SELECT luajit_s('base64', 'hello');  -- → aGVsbG8=

-- 表函数类库（dicom/dirscan）装完直接当 source 用
SELECT * FROM luajit_table('dicom', list := '文件路径');
```

> **v0.30 及更早**：`quick_compile` 协议（已移除）——`SET VARIABLE src = (SELECT content FROM read_text('https://raw.githubusercontent.com/alitrack/duckdb-luajit-libs/main/libs/<cat>/<lib>.lua'))` + `luajit_module(mode := 'quick_compile', sql_name := 'x', source := getvariable('src'))`。

## 贡献一个库（分类规则）

1. **选对分类目录**：数据源（读外部数据）→ `datasource/`；数据结构解析 → `parser/`；
   标量函数 → `udf/`；网络/API → `network/`；C 库绑定 → `ffi/`
2. **头部元数据**（`-- @key: value`，格式固定，未来脚本扫描生成索引）：
   `@lib`（库名）/ `@category` / `@desc`（一句话）/ `@source`（original 或 vendored URL+许可）/ `@requires`（依赖）
3. 纯 Lua、单文件、零外部依赖（或 vendored 进库内并标注来源）
4. 库尾部是 `return function(...)` 形式（luajit_module 的调用约定）
5. 提交 PR——merge 后即可被 `install` / `list_remote` 加载

## 边界（诚实）

- **纯 Lua 库直接可用**；带 C 依赖的（lpeg/luasocket/lua-cjson）需要 FFI 桥或
  系统 .so——纯 Lua 替代优先（如 json 用 rxi 纯 Lua 版，非 lua-cjson）
- 安装协议 = `install`/`list_remote`（内置包管理，INDEX 索引 + 本地缓存）；依赖管理（require 链）
  靠"单文件自包含"约定解决
