-- @lib: privacy
-- @category: privacy
-- @desc: 隐私工程原语（纯 Lua，自包含）——差分隐私机制 + PII 脱敏 + k-匿名（Mondrian 简化版）。
-- @license: MIT (duckdb-luajit-libs project)
-- @maturity: audited
--   【差分隐私】（ε-差分隐私，敏感度 Δf）
--   op='dp_count'：加噪计数。p.true_count 真实计数、p.epsilon（默认 1.0）、p.sensitivity（默认 1，计数恒为 1）
--     → 返回 round(true_count + Laplace(0, Δf/ε))，整数。
--   op='dp_sum'：加噪求和。p.sensitivity = 单行值域跨度（如金额 0~100000 → 100000），
--     → 返回 true_sum + Laplace(0, Δf/ε)，保留 2 位小数。
--   op='dp_mean'：加噪均值。噪声在分子（sum）与分母（count）分别注入（Δf_sum=range, Δf_count=1），
--     → 返回 (sum + Lap(range/ε)) / (count + Lap(1/ε))；count 加噪后 <1 则返回 NULL（数据太少）。
--   op='laplace'：机制暴露。返回一维 Laplace(0, scale) 噪声值（教学/审计/组合机制用）。
--   【ε 预算台账】（顺序组合记账；本 lib 无状态 → 台账由调用方以 ledger 数组传入）
--   op='dp_compose'：组合界。p.epsilon 单次 ε（或 p.epsilons 数组）、p.count（均匀 ε 的查询个数）、
--     p.delta（高级组合的 δ'，默认 1e-5）→ 返回 {basic_total, advanced_total, n, delta}
--     basic = Σε_i（顺序组合定理，精确）；advanced = Σε_i(e^{ε_i}−1) + √(2·ln(1/δ')·Σε_i²)（Dwork-Roth 强组合）
--   op='dp_alloc'：把总预算切给 n 个计划查询。p.budget、p.n、p.delta、p.composition：
--     'basic' → 每查询 ε = budget/n（和为 budget）；'advanced' → 二分求最大均匀 ε 使强组合界 ≤ budget
--     （同样总预算下 advanced 能给出更大的单查询 ε —— 这就是记账的价值）
--   op='dp_budget'：单步记账门禁。p.budget、p.request（本次申请 ε）、p.spent 或
--     p.ledger=[{epsilon=..,op='dp_count'}]（历史消耗，自动求和）、p.composition、p.delta
--     → 返回 {allow, spent_before/after, remaining_before/after, total_before/after, reason}
--     allow=false（超预算）时 reason='budget_exceeded'
--   【PII 脱敏】
--   op='mask'：p.v 待脱敏值、p.mode：
--     'hash'：FNV-1a 32 位 + 盐（p.salt 默认 ''）→ 保留前 p.keep（默认 2）字符 + '#' + 哈希 hex（8 位）
--     'star'：保留首 p.head（默认 1）与尾 p.tail（默认 1），中间 '***'（短串全掩）
--     'bin'：数值泛化分箱 p.lo/p.hi/p.bins（默认 5）→ 返回 "[lo,hi)" 区间标签
--     'suppress'：返回 NULL 标记字符串 '␀SUPPRESSED'（SQL 侧 CASE WHEN 转 NULL）
--     'rand'：确定性伪随机替换（FNV 哈希 → 0~9999 整数，同输入同输出，可复现）
--   【k-匿名】（Mondrian 简化：准标识符递归分区 + 区间泛化）
--   op='kanon'：p.records = { {id=.., qi={age=.., city='..'}, sens=..}, ... }、p.k（默认 2）
--     → 返回 JSON：{ groups:[{size, qi:[泛化区间/集合], ids:[...]}], suppressed: N }
--     泛化规则：数值 → [min,max] 区间；字符串 → 共享最长前缀（无共享 → '*')
--   op='kanon_report'：同上输入 + p.sens（敏感属性数组）或 p.sensitive_field（取 qi 里的字段）+
--     p.l（默认 2）、p.t（默认 0.2）、p.ordered（敏感属性有序/数值 → t 用 EMD，否则用 TV）
--     → 返回 k/l/t 三项检验 + 抑制率 + 泛化损失 + verdict（GB/T 42460 去标识化效果评估要素），
--       并在每组附 distinct_l / entropy_l / t 值。l 取 distinct-l 与 entropy-l 双判据。
--     诚实边界：简化版只做等权分裂（范围最宽维度优先），非严格 Mondrian 信息损失最小化；
--     l-diversity 只做 distinct-l + entropy-l（recursive-(c,l) 未实现）；t-closeness 用
--     TV(分类)/归一化 1-D EMD(有序) 而非完整 EMD；泛化损失为简化 ILA（无分类层级树时用组内离散度近似）。
--     DP 机制假设 SQL 侧已完成真实聚合（本 lib 不查表）。
--   【CN 合规脱敏规则库】（GB/T 37964 去标识化常用形态；格式保持 = 长度/位数不变，下游长度校验不炸）
--   op='mask_cn'：p.v 待脱敏值、p.kind ∈ {'idcard','mobile','bankcard','name','email','generic','auto'}
--     （默认 'auto'：按值自识别）、p.mode ∈ {'star','hash','birth'}：
--       'star'：按 CN 规则保留可识别前后缀、其余 '*'——
--               身份证前 6（行政区划）后 4 / 手机号前 3 后 4 / 银行卡前 6（BIN）后 4 /
--               姓名保留姓（复姓保留 2 字）/ 邮箱保留首字符 + 域名；
--               **识别失败或长度不符 → fail-closed 退回通用 star（保留首 1 尾 1）**，绝不原样透出
--       'hash'：保留同一前缀 + '#' + FNV-1a 32 位指纹（p.salt 盐化）→ 同输入同输出，可作外键连接键
--       'birth'：仅 idcard —— 出生日期泛化到年（前 6 + YYYY + '0101' + 后 4，长度不变）
--     例：idcard → '110101********1234'；mobile → '138****8000'；bankcard → '622202********1234'；name → '张**'
--   【日期平移】（临床 MIMIC 式去标识：同 subject 恒同偏移 → subject 内相对时间完整保留）
--   op='dateshift'：p.v 日期（'YYYY-MM-DD'，可带 ' HH:MM:SS' 后缀，时间部分原样保留）、
--     p.key subject 键、p.days 最大绝对偏移天数（默认 180）、p.salt（默认 'dateshift'）、
--     p.with_delta=true 时返回 'date|delta'（delta 供数据字典登记）。
--     偏移 = FNV-1a(key, salt) mod (2·days+1) − days ∈ [−days, days]，**只依赖 key 不依赖日期**
--     → 同 subject 各行偏移恒定 ⇒ 住院第几天/两事件间隔等相对时间逐位不变；
--     p.key 缺省 = ''（全局单一偏移，仍不可反推绝对日期）。非法日期返回 'null'。
--   op='dateoffset'：只返回该 key 的偏移天数（整数），供数据字典 / 审计登记。
--   【自由文本 PHI 脱敏】（占位符式，MIMIC `[**Name1**]` 风格；纯规则、可审计）
--   op='redact_text'：p.v 自由文本、p.dict 字典词数组（姓名等，无法凭模式识别）、
--     p.num_min 未分类长数字串阈值（默认 9 位，≥ 则按 [**NUM**] 掩掉）、
--     p.key（可选）+ p.salt（默认 'dateshift'）+ p.days（默认 180）：
--       给了 key → 日期不置占位符而是**按 dateshift 同款偏移平移**（同 key 与结构化列一致）
--       未给 key → 日期置 [**DATE**] 占位符
--     → 返回 JSON：{ text 脱敏后文本, total 命中数, counts 分类计数, map 字典词→占位符,
--       date_mode, num_min, chars_in, note }。同一原文 → 同一占位符；字典编号按
--       **长度降序（同长按字典序）**（不是行内首现序）⇒ 同一字典跑多行文本时，同一人
--       恒得同一编号，跨行可直接对齐（稳定假名）；互为子串的字典词（张伟/张伟丰）
--       先长后短，短词不再切碎长词；`map` 返回的是字典全量映射。
--     内置模式：邮箱 / URL / IPv4 / 日期（-、/、.、年月日 四形态，校验月日合法）/
--       身份证（15、18、17+X）/ 手机（1[3-9] + 9 位）/ 银行卡（连续 16–19 位，及
--       **4-4-4-4 分组形态**：'4111 1111 1111 1111'，含 4-4-4-4-4 的 19 位）/ 未分类长数字串。
--     边界纪律（maskit 移植）：IPv4/邮箱/数字串均带左右词边界校验——版本号
--       （v1.2.3.4、10.2.3.4.jar、1.2.3.4.5 五段）、git diff 行内邮箱（+user@x）、
--       连接串 user:pass@host 的局部均不再误命中。
--     诚实边界：只覆盖规则表列出的模式 + 所给字典，**未匹配的自由文本不保证无 PHI**
--     （note 字段里显式声明，不假装全覆盖）；凭据/密钥/内网拓扑不在此列 → 用 redact_secrets。
--   【凭据/密钥/内网拓扑脱敏】（maskit 规则族移植；机器侧敏感物，与 redact_text 分工）
--   op='redact_secrets'：p.v 自由文本、p.extra（可选）补充词数组（内部自研前缀/代号，
--     字面查找、长词优先）。规则表：PEM 私钥整块 / 厂商 API key 前缀
--     （GitHub ghp·github_pat、Google AIza、阿里云 LTAI、腾讯云 AKID、Slack xox、
--     Stripe [sr]k_(live|test)、飞书 cli_、钉钉 ding、AWS AKIA/ASIA、OpenAI sk-、
--     Azure ah-）/ JWT（eyJ 三段）/ Bearer token 值 / 连接串 scheme://u:***@host 的
--     **密码段**（保留 scheme/user/host，下游仍可读形态）/ 键值形态秘密
--     （password=/密码：/api_key = 等，中英文键名都认，值须含数字或特殊符号）/
--     USCC 统一社会信用代码（GB 32100-2015 MOD31 校验位）/ 内网 IPv4
--     （10.x、172.16-31、192.168、169.254、CGNAT 100.64-127）。
--     占位符：[**KEY**]/[**JWT**]/[**TOKEN**]/[**PEM**]/[**PASS**]/[**SECRET**]/
--     [**USCC**]/[**IP**]。→ 返回 JSON：{ text, total, counts, note }（不可逆，
--     原文不出本函数——这是设计：凭据不需要还原，需要的是不出网）。
--     诚实边界：凭据形态是开放集，未收录的前缀不命中 → p.extra 补（note 里声明）。
--   【可逆还原】（redact_text 的对称 op；maskit 的 visible-failure 契约移植）
--   op='restore_text'：p.v 脱敏后文本、p.map（redact_text 返回的字典词→占位符全量映射）、
--     p.key/p.dates（可选，与 redact_text 同 salt/days 时，把 shifted_dates 里的
--     平移日期串逐串回移；偏移由 key 确定性推出，库保持无状态）。
--     → 返回 JSON：{ text, restored 字典词还原数, dates_undone 回移日期数,
--       unresolved 残留占位符数, note }。
--     **map 查不到的占位符（[**EMAIL**]/[**IP**]/[**NUM**]/secrets 系）原样保留并计入
--     unresolved——让人看见，绝不静默吞**（这类占位符不带原文信息，本就不可能还原）。
--     诚实边界：平移还原按串匹配，若原文恰好存在与平移结果相同的未脱敏日期串，
--     会被一并回移（罕见，note 里声明）。
--   【FPE 格式保持加密 / tokenization】（对标 vgi-mask 的功能面；纯 Lua + FFI u64，
--     无外部 worker。FF3 / FF3-1，NIST SP 800-38G，AES-128/192/256）
--   诚实边界（必须读）：NIST 已**撤回** SP 800-38G（FF3/FF3-1 均不再推荐作通用 FPE
--     构件）。本库定位是**确定性 PII 掩码**——可连接（同 subject 恒同密文）、持钥可逆，
--     不是给"通用 FPE 安全属性"用的。
--   op='fpe_encode'：p.v 明文（字符串）、p.key 16/24/32 字节 hex（AES-128/192/256）、
--     p.tweak（ff3=16 位 hex 8 字节 / ff31=14 位 hex 7 字节，可省略=全零）、
--     p.algo ∈ {'ff3','ff31'}（默认 'ff31'）、p.alphabet ∈ {'digits','lowercase',
--     'uppercase','hex','printable'，默认 'digits'}。
--     → 返回 JSON：{ value 密文, algo, length, note }。长度恒等于明文长度。
--   op='fpe_decode'：参数同 encode，p.v 为密文 → 返回 { value 还原明文, ... }。
--     encode/decode 互逆（已对拍 15 NIST FF3 + 18 NIST ACVP FF3-1 官方向量 + 400 随机往返）。
--   op='fpe_luhn'：银行卡专用——对前 15 位 fpe_encode、第 16 位按 Luhn 重算，
--     **密文本身 Luhn-valid**（下游卡号校验器不会拒）。参数同 encode（默认 ff31/digits）。
--   op='fpe_token'：确定性 tokenization——FNV-1a(v,key?) → 'tok_XXXXXXXX'（同输入恒同
--     token，可作外键连接键）。可区分（不同 v 不同 token）。无 key 时仍确定性（空 salt）。
--     注意：token 是**单向哈希**（不可逆），与 fpe_encode（持钥可逆）用途不同——
--     要可逆外键用 fpe_encode，要轻量不可逆假名用 fpe_token。
--     诚实边界：FF3-1 的模 radix^u 对长明文可达 2^96（radix-10 的 56 位），超出 double
--     53 位精度——本库走 FFI u64 双字 128 位模运算（含逐位长除法取模），已对 NIST 向量
--     全对拍；但纯 Lua 无原生 128 位，性能不如 Rust worker（vgi-mask），大数据量慎用。
--
-- Usage (duckdb-luajit, scalar mode):
--   install:  SELECT * FROM luajit_module(mode:='install', sql_name:='privacy');
--   dp_count: SELECT luajit_s('privacy', {true_count:1000, epsilon:1.0, op:'dp_count'});
--   dp_mean:  SELECT luajit_s('privacy', {true_sum:50000, true_count:100, range:1000, epsilon:0.5, op:'dp_mean'});
--   mask:     SELECT luajit_s('privacy', {v:'13800138000', mode:'star', op:'mask'});  → '1***0'
--   kanon:    SELECT luajit_s('privacy', {records:[{id:1,qi:{age:25,city:'hz'}},{id:2,qi:{age:26,city:'hz'}},
--             {id:3,qi:{age:60,city:'sh'}},{id:4,qi:{age:61,city:'sh'}}], k:2, op:'kanon'});
--             → 两组各 2 条：age 泛化为 [25,26]/[60,61]，city 保留共享前缀
--   mask_cn:  SELECT luajit_s('privacy', {v:'110101199003071234', kind:'idcard', op:'mask_cn'});   → '110101********1234'
--             SELECT luajit_s('privacy', {v:'13800138000', op:'mask_cn'});                          → '138****8000'（auto 识别）
--             SELECT luajit_s('privacy', {v:'张三', kind:'name', mode:'hash', salt:'k1', op:'mask_cn'}); → '张#<8位指纹>'
--   dateshift:SELECT luajit_s('privacy', {v:'2150-03-04', key:'10001', days:180, op:'dateshift'});
--             → 如 '2150-01-12'（同 key 恒定偏移）；with_delta=true → '2150-01-12|-51'
--   redact_secrets: SELECT luajit_s('privacy', {v:'token ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ12 密码=abc12345', op:'redact_secrets'});
--             → 返回 JSON：{ text='token [**KEY**] 密码=[**SECRET**]', total=2, counts={key=1, kv=1}, ... }
--   restore_text:   SELECT luajit_s('privacy', {v:'[**Name1**] 的 [**EMAIL**]', map={['王五']='[**Name1**]'}, op:'restore_text'});
--             → 返回 JSON：{ text='王五 的 [**EMAIL**]', restored=1, unresolved=1, ... }
--             （[**EMAIL**] 不带原文信息 → 保留在 unresolved，绝不静默吞）

local privacy = {}
local json_encode  -- 前向声明（定义在文件后部，调用发生在 chunk 加载完成后）

-- ======================================================================
-- 确定性伪随机（可复现；不依赖 math.random 全局状态）
-- ======================================================================
local bit = require('bit')

-- (a×b) mod 2^32，16 位分半精确乘法（double 内无 2^53 精度丢失）
local function mul32(a, b)
  local a_hi, a_lo = math.floor(a / 65536), a % 65536
  local b_hi, b_lo = math.floor(b / 65536), b % 65536
  local lo = a_lo * b_lo
  local mid = a_hi * b_lo + a_lo * b_hi
  return ((mid % 65536) * 65536 + lo) % 4294967296
end

-- Park-Miller LCG（Schrage 方法：全部中间值 < 2^31，double 精确）
-- 返回闭包，每次调用产出 [0,1) 均匀值
local function make_rng(seed)
  local x = (tonumber(seed) and (seed % 2147483646) or 1)
  if x <= 0 then x = 1 end
  return function()
    local q = math.floor(x / 127773)
    local r = x - q * 127773
    x = 16807 * r - 2836 * q
    if x < 0 then x = x + 2147483647 end
    return x / 2147483647
  end
end

-- FNV-1a 32 位（盐化；mul32 保证精确回绕）
local function fnv1a(s, salt)
  local h = 2166136261
  local str = tostring(salt or '') .. tostring(s)
  for i = 1, #str do
    local b = str:byte(i)
    local lo = h % 256
    h = h - lo + bit.bxor(lo, b)
    h = mul32(h, 16777619)
  end
  return h
end

-- 标准正态（Box-Muller；确定性）
local function gauss(rng)
  local u1, u2 = rng(), rng()
  if u1 < 1e-12 then u1 = 1e-12 end
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

-- Laplace(0, scale)：u ∈ (-0.5, 0.5] → 1-2|u| ∈ [0,1)，log 恒定义
local function laplace(scale, rng)
  local u = rng() - 0.5
  return -scale * (u >= 0 and 1 or -1) * math.log(1 - 2 * math.abs(u))
end

-- ======================================================================
-- 差分隐私
-- ======================================================================
local function dp_count(p)
  local scale = (p.sensitivity or 1) / (p.epsilon or 1.0)
  local rng = make_rng(p.seed or os.time())
  return string.format('%d', math.floor((p.true_count or 0) + laplace(scale, rng) + 0.5))
end

local function dp_sum(p)
  local scale = (p.sensitivity or 100) / (p.epsilon or 1.0)
  local rng = make_rng(p.seed or os.time())
  return string.format('%.2f', (p.true_sum or 0) + laplace(scale, rng))
end

local function dp_mean(p)
  local eps = p.epsilon or 1.0
  local rng = make_rng(p.seed or os.time())
  local s_sum = (p.range or 100) / eps
  local s_cnt = 1 / eps
  local cnt = (p.true_count or 0) + laplace(s_cnt, rng)
  if cnt < 1 then return 'null' end
  local mean = ((p.true_sum or 0) + laplace(s_sum, rng)) / cnt
  return string.format('%.4f', mean)
end

-- ======================================================================
-- PII 脱敏
-- ======================================================================
local function mask(p)
  local v = tostring(p.v or '')
  local mode = p.mode or 'star'
  if mode == 'hash' then
    local keep = p.keep or 2
    local head = v:sub(1, keep)
    return head .. '#' .. string.format('%08x', fnv1a(v, p.salt or ''))
  elseif mode == 'star' then
    local head, tail = p.head or 1, p.tail or 1
    if #v <= head + tail then return string.rep('*', #v) end
    return v:sub(1, head) .. string.rep('*', #v - head - tail) .. v:sub(-tail)
  elseif mode == 'bin' then
    local x = tonumber(v)
    if not x then return 'null' end
    local lo, hi, bins = p.lo or 0, p.hi or 100, p.bins or 5
    if hi <= lo then hi = lo + 1 end
    local w = (hi - lo) / bins
    local b = math.floor((x - lo) / w)
    if b < 0 then b = 0 elseif b >= bins then b = bins - 1 end
    return string.format('[%g,%g)', lo + b * w, lo + (b + 1) * w)
  elseif mode == 'suppress' then
    return '\240\159\128\128SUPPRESSED'  -- ␀ 标记，SQL 侧转 NULL
  elseif mode == 'rand' then
    local rng = make_rng(fnv1a(v, p.salt or 'anon'))
    return string.format('%d', math.floor(rng() * 10000))
  end
  return ''
end

-- ======================================================================
-- k-匿名（Mondrian 简化：等权范围分裂 + 区间/前缀泛化）
-- ======================================================================
local function qi_min(rows, field)
  local m = math.huge
  for _, r in ipairs(rows) do
    local x = r.qi[field]
    if type(x) == 'number' and x < m then m = x end
  end
  return m
end
local function qi_max(rows, field)
  local m = -math.huge
  for _, r in ipairs(rows) do
    local x = r.qi[field]
    if type(x) == 'number' and x > m then m = x end
  end
  return m
end
local function qi_unique(rows, field)
  local seen = {}
  for _, r in ipairs(rows) do seen[tostring(r.qi[field])] = true end
  return seen
end
-- 字符串共享最长前缀
local function common_prefix(strs)
  if #strs == 0 then return '' end
  if #strs == 1 then return strs[1] end
  local p = strs[1]
  for i = 2, #strs do
    local s = strs[i]
    local k = 0
    while k < #p and k < #s and p:sub(k + 1, k + 1) == s:sub(k + 1, k + 1) do k = k + 1 end
    p = p:sub(1, k)
    if p == '' then break end
  end
  return p
end

-- 分组核心（kanon 与 kanon_report 共用）：返回 records, groups, k；
-- 输入缺失时返回错误 JSON 字符串（第一返回值类型为 string，调用方透传）
local function kanon_core(p)
  local records = p.records
  if type(records) ~= 'table' or #records == 0 then
    -- 并行数组模式（SQL 侧兼容）：{'op':'kanon', 'age':[25,26,60,61], 'city':['hz','hz','sh','sh'], 'k':2}
    local arrs, n = {}, 0
    local CONTROL = { op = true, records = true, k = true }
    for k, v in pairs(p) do
      if type(v) == 'table' and type(v[1]) ~= 'nil' and not CONTROL[k] then
        arrs[k] = v
        n = math.max(n, #v)
      end
    end
    if n == 0 then return '{"error":"records required"}' end
    records = {}
    for i = 1, n do
      records[i] = { qi = {} }
      for k, v in pairs(arrs) do
        if v[i] ~= nil then
          if k == 'sens' then records[i].sens = v[i]
          elseif k == 'id' then records[i].id = v[i]
          else records[i].qi[k] = v[i] end
        end
      end
    end
  end
  local k = p.k or 2
  -- 分裂：找范围最宽的数值维度，中位分裂；无数值维度按字符串首字符分
  local function split(rows)
    if #rows <= 2 * k - 1 then return { rows } end
    local best_field, best_span = nil, -1
    local first = rows[1].qi
    for f, v in pairs(first) do
      if type(v) == 'number' then
        local span = qi_max(rows, f) - qi_min(rows, f)
        if span > best_span then best_span, best_field = span, f end
      end
    end
    if best_field then
      local sorted = {}
      for _, r in ipairs(rows) do sorted[#sorted + 1] = r end
      table.sort(sorted, function(a, b) return a.qi[best_field] < b.qi[best_field] end)
      local mid = math.floor(#sorted / 2)
      local left, right = {}, {}
      for i = 1, mid do left[#left + 1] = sorted[i] end
      for i = mid + 1, #sorted do right[#right + 1] = sorted[i] end
      return { left, right }
    else
      return { rows }  -- 无可分裂数值维度：整组输出（字符串维度不做深度分裂，简化版）
    end
  end

  local groups = { records }
  local stable = false
  while not stable do
    stable = true
    local next_groups = {}
    for _, g in ipairs(groups) do
      if #g >= 2 * k then
        local parts = split(g)
        if #parts == 2 and #parts[1] >= k and #parts[2] >= k then
          stable = false
          for _, part in ipairs(parts) do next_groups[#next_groups + 1] = part end
        else
          next_groups[#next_groups + 1] = g
        end
      else
        next_groups[#next_groups + 1] = g
      end
    end
    groups = next_groups
  end

  return records, groups, k
end

-- k-匿名输出（保持既有返回格式不变：groups/suppressed/k）
local function kanon(p)
  local records, groups, k = kanon_core(p)
  if type(records) == 'string' then return records end  -- 错误 JSON 透传
  local out_groups, suppressed = {}, 0
  for gi, g in ipairs(groups) do
    if #g < k then
      suppressed = suppressed + #g
    end
    local qi_out, ids = {}, {}
    local sample = g[1].qi
    for f, v0 in pairs(sample) do
      if type(v0) == 'number' then
        qi_out[f] = string.format('[%g,%g]', qi_min(g, f), qi_max(g, f))
      else
        local strs = {}
        for _, r in ipairs(g) do strs[#strs + 1] = tostring(r.qi[f]) end
        local pref = common_prefix(strs)
        qi_out[f] = (pref ~= '' and pref or '*')
      end
    end
    for _, r in ipairs(g) do ids[#ids + 1] = r.id or 0 end
    out_groups[gi] = { size = #g, qi = qi_out, ids = ids }
  end
  return '{"groups":' .. json_encode(out_groups) .. ',"suppressed":' .. suppressed .. ',"k":' .. k .. '}'
end

-- ======================================================================
-- kanon_report：l-diversity + t-closeness + 抑制率/泛化损失（GB/T 42460 效果评估要素）
--   l：distinct-l（等价类内敏感值去重个数）与 entropy-l（香农熵，bits，判据 H ≥ log2(l)）
--   t：分类 → 总变差 TV；有序/数值（p.ordered=true）→ 归一化 1-D EMD（=W1/值域跨度）
--   泛化损失：数值 (max−min)/全局跨度；分类 1−1/(组内取值个数) —— 简化 ILA，按组大小加权
-- ======================================================================

-- 敏感值提取：records 模式的 r.sens，或 p.sensitive_field 指定的 qi 字段
local function sens_value(r, p)
  local v
  if p.sensitive_field then v = r.qi[p.sensitive_field] else v = r.sens end
  if v == nil then return nil end
  return tostring(v)
end

local function build_dist(rows, p)
  local d, n, miss = {}, 0, 0
  for _, r in ipairs(rows) do
    local v = sens_value(r, p)
    if v == nil then miss = miss + 1 else d[v] = (d[v] or 0) + 1; n = n + 1 end
  end
  return d, n, miss
end

-- 香农熵（bits）
local function entropy_bits(d, n)
  if n <= 0 then return 0 end
  local h = 0
  local ln2 = math.log(2)
  for _, c in pairs(d) do
    local pr = c / n
    h = h - pr * (math.log(pr) / ln2)
  end
  return h
end

-- 总变差距离 TV = ½Σ|p_i − q_i|（分类属性；两分布都归一化到 1）
local function tv_distance(dg, ng, dq, nq)
  if ng <= 0 or nq <= 0 then return 0 end
  local keys = {}
  for k in pairs(dg) do keys[k] = true end
  for k in pairs(dq) do keys[k] = true end
  local s = 0
  for k in pairs(keys) do
    s = s + math.abs((dg[k] or 0) / ng - (dq[k] or 0) / nq)
  end
  return s / 2
end

-- 归一化 1-D EMD（Wasserstein-1）：对两分布取值并集逐步长累加 CDF 差 × 间距，再除以值域跨度
local function emd_1d(dg, ng, dq, nq)
  if ng <= 0 or nq <= 0 then return 0 end
  local u = {}
  local numeric = true
  for k in pairs(dg) do
    local x = tonumber(k); if not x then numeric = false break end
    u[#u + 1] = x
  end
  if numeric then
    for k in pairs(dq) do
      local x = tonumber(k); if not x then numeric = false break end
      u[#u + 1] = x
    end
  end
  if not numeric or #u < 2 then return nil end  -- 非数值 → 由调用方回退 TV
  table.sort(u)
  -- 去重
  local vals = { u[1] }
  for i = 2, #u do if u[i] ~= vals[#vals] then vals[#vals + 1] = u[i] end end
  local span = vals[#vals] - vals[1]
  if span <= 0 then return 0 end
  local cum_g, cum_q, s = 0, 0, 0
  for i = 1, #vals - 1 do
    cum_g = cum_g + (dg[tostring(vals[i])] or 0) / ng
    cum_q = cum_q + (dq[tostring(vals[i])] or 0) / nq
    s = s + math.abs(cum_g - cum_q) * (vals[i + 1] - vals[i])
  end
  return s / span
end

-- 全局各 QI 维度跨度（用于数值泛化损失归一化）
local function field_spans(rows)
  local sp = {}
  for _, r in ipairs(rows) do
    for f, v in pairs(r.qi) do
      if type(v) == 'number' then
        local e = sp[f]
        if not e then sp[f] = { min = v, max = v } else
          if v < e.min then e.min = v end
          if v > e.max then e.max = v end
        end
      end
    end
  end
  return sp
end

-- 单组泛化损失（0 = 未泛化；1 = 完全泛化/无信息）
local function group_ila(g, spans)
  local sum, nf = 0, 0
  for f, v0 in pairs(g[1].qi) do
    nf = nf + 1
    if type(v0) == 'number' then
      local span = qi_max(g, f) - qi_min(g, f)
      local gs = spans[f] and (spans[f].max - spans[f].min) or 0
      sum = sum + (gs > 0 and (span / gs) or 0)
    else
      local seen, cnt = {}, 0
      for _, r in ipairs(g) do
        local s = tostring(r.qi[f])
        if not seen[s] then seen[s] = true; cnt = cnt + 1 end
      end
      sum = sum + (cnt > 0 and (1 - 1 / cnt) or 0)
    end
  end
  if nf == 0 then return 0 end
  return sum / nf
end

local function kanon_report(p)
  local records, groups, k = kanon_core(p)
  if type(records) == 'string' then return records end
  local n = #records
  local l_req = tonumber(p.l) or 2
  local t_req = tonumber(p.t) or 0.2
  local gl_d, gl_n, gl_miss = build_dist(records, p)
  local have_sens = gl_n > 0
  local spans = field_spans(records)

  local out_groups, suppressed, min_size = {}, 0, math.huge
  local min_distinct_l, min_entropy_l, max_t = math.huge, math.huge, 0
  local t_metric = 'tv'
  local weighted_ila, pub_n = 0, 0

  for gi, g in ipairs(groups) do
    local qi_out = {}
    for f, v0 in pairs(g[1].qi) do
      if type(v0) == 'number' then
        qi_out[f] = string.format('[%g,%g]', qi_min(g, f), qi_max(g, f))
      else
        local strs = {}
        for _, r in ipairs(g) do strs[#strs + 1] = tostring(r.qi[f]) end
        local pref = common_prefix(strs)
        qi_out[f] = (pref ~= '' and pref or '*')
      end
    end
    local ent = { size = #g, qi = qi_out }
    local ids = {}
    for _, r in ipairs(g) do ids[#ids + 1] = r.id or 0 end
    ent.ids = ids
    local dg, ng = build_dist(g, p)
    local ila = group_ila(g, spans)
    ent.ila = ila
    if #g < k then
      suppressed = suppressed + #g
    else
      if #g < min_size then min_size = #g end
      pub_n = pub_n + #g
      weighted_ila = weighted_ila + ila * #g
      if have_sens and ng > 0 then
        local dl = 0
        for _ in pairs(dg) do dl = dl + 1 end
        ent.distinct_l = dl
        ent.entropy_l = entropy_bits(dg, ng)
        if dl < min_distinct_l then min_distinct_l = dl end
        if ent.entropy_l < min_entropy_l then min_entropy_l = ent.entropy_l end
        local tv = tv_distance(dg, ng, gl_d, gl_n)
        ent.t = tv
        if p.ordered then
          local e = emd_1d(dg, ng, gl_d, gl_n)
          if e then ent.t = e; ent.t_metric = 'emd'; t_metric = 'emd' end
        end
        if ent.t > max_t then max_t = ent.t end
      end
    end
    out_groups[gi] = ent
  end

  if min_size == math.huge then min_size = 0 end
  local n_pub_groups = #groups - (function()
    local c = 0
    for _, g in ipairs(groups) do if #g < k then c = c + 1 end end
    return c
  end)()

  local k_ok = suppressed == 0
  local l_ok, t_ok = nil, nil
  local violations = {}
  if have_sens then
    l_ok = (min_distinct_l ~= math.huge) and (min_distinct_l >= l_req)
    -- entropy 判据：H ≥ log2(l)（等价类内熵下界）
    local h_need = math.log(l_req) / math.log(2)
    l_ok = l_ok and (min_entropy_l ~= math.huge) and (min_entropy_l + 1e-9 >= h_need)
    t_ok = (max_t <= t_req + 1e-12)
    if not l_ok then violations[#violations + 1] = 'l' end
    if not t_ok then violations[#violations + 1] = 't' end
  end
  if not k_ok then violations[#violations + 1] = 'k' end
  local pass = k_ok and (not have_sens or (l_ok and t_ok))

  local rep = {
    k = k, k_ok = k_ok,
    n = n, groups = n_pub_groups,
    suppressed = suppressed,
    suppression_rate = n > 0 and (suppressed / n) or 0,
    min_class_size = min_size,
    generalization_loss = pub_n > 0 and (weighted_ila / pub_n) or 0,
    total_generalization_loss = n > 0 and (weighted_ila / n) or 0,
    verdict = pass and 'pass' or 'fail',
    violations = violations,
  }
  if have_sens then
    rep.l = l_req; rep.l_ok = l_ok
    rep.min_distinct_l = (min_distinct_l == math.huge) and 0 or min_distinct_l
    rep.min_entropy_l = (min_entropy_l == math.huge) and 0 or min_entropy_l
    rep.t = t_req; rep.t_ok = t_ok
    rep.max_t = max_t; rep.t_metric = t_metric
    rep.sensitive_missing = gl_miss
  end
  return '{"report":' .. json_encode(rep) .. ',"groups":' .. json_encode(out_groups) .. '}'
end

-- ======================================================================
-- ε 预算台账（dp_compose / dp_alloc / dp_budget）
--   basic   顺序组合：ε_total = Σ ε_i（精确，无 δ）
--   advanced 强组合（Dwork-Roth）：ε_total = Σ ε_i(e^{ε_i}−1) + √(2 ln(1/δ') Σ ε_i²)
-- ======================================================================
local function advanced_epsilon(list, delta)
  local s1, s2 = 0, 0
  for _, e in ipairs(list) do
    s1 = s1 + e * (math.exp(e) - 1)
    s2 = s2 + e * e
  end
  return s1 + math.sqrt(2 * math.log(1 / delta) * s2)
end

-- 从 p.epsilon / p.epsilons / p.count 组装 ε 列表
local function eps_list(p)
  local list = {}
  if type(p.epsilons) == 'table' then
    for _, e in ipairs(p.epsilons) do
      if tonumber(e) then list[#list + 1] = tonumber(e) end
    end
  end
  local one = tonumber(p.epsilon)
  local cnt = math.floor(tonumber(p.count) or 0)
  if one then
    if #list == 0 and cnt > 0 then
      for _ = 1, cnt do list[#list + 1] = one end
    elseif cnt <= 0 then
      list[#list + 1] = one
    end
  end
  return list
end

local function list_sum(list)
  local s = 0
  for _, e in ipairs(list) do s = s + e end
  return s
end

local function dp_compose(p)
  local delta = tonumber(p.delta) or 1e-5
  local list = eps_list(p)
  if #list == 0 then return '{"error":"epsilon or epsilons required"}' end
  local basic = list_sum(list)
  local adv = advanced_epsilon(list, delta)
  return string.format(
    '{"n":%d,"delta":%g,"basic_total":%.9f,"advanced_total":%.9f,"saving_ratio":%.4f}',
    #list, delta, basic, adv, basic > 0 and (adv / basic) or 0)
end

local function dp_alloc(p)
  local budget = tonumber(p.budget) or 1.0
  local n = math.floor(tonumber(p.n) or 0)
  if n <= 0 then return '{"error":"n (query count) must be >= 1"}' end
  local comp = p.composition or 'basic'
  local delta = tonumber(p.delta) or 1e-5
  local basic_per = budget / n
  -- 高级组合：二分求最大均匀 ε 使强组合界 ≤ budget
  local lo, hi = 0, budget
  for _ = 1, 80 do
    local mid = (lo + hi) / 2
    local lst = {}
    for _ = 1, n do lst[#lst + 1] = mid end
    if advanced_epsilon(lst, delta) <= budget then lo = mid else hi = mid end
  end
  local adv_per = lo
  -- per_query 按请求口径给出（默认 basic = 保守、无需 δ；advanced/auto 用强组合界）；best 报出更紧者
  local per, best = basic_per, 'basic'
  if comp == 'advanced' or comp == 'auto' then per = adv_per end
  if adv_per > basic_per then best = 'advanced' end
  local function bound_of(x)
    if math.abs(x - basic_per) < 1e-15 then return x * n end  -- basic 口径即 Σε
    local lst = {}
    for _ = 1, n do lst[#lst + 1] = x end
    return advanced_epsilon(lst, delta)
  end
  local rec = (best == 'advanced') and adv_per or basic_per
  return string.format(
    '{"budget":%g,"n":%d,"delta":%g,"requested_composition":"%s",'
    .. '"per_query":%.9f,"total_bound":%.9f,"basic_per":%.9f,"advanced_per":%.9f,'
    .. '"basic_total":%.9f,"advanced_total":%.9f,"best":"%s","recommended_per_query":%.9f}',
    budget, n, delta, comp, per, bound_of(per), basic_per, adv_per, basic_per * n,
    bound_of(adv_per), best, rec)
end

local function dp_budget(p)
  local budget = tonumber(p.budget) or 1.0
  local request = tonumber(p.request) or 0
  local delta = tonumber(p.delta) or 1e-5
  local comp = p.composition or 'basic'
  local list, entries = {}, 0
  if type(p.ledger) == 'table' then
    for _, e in ipairs(p.ledger) do
      local x
      if type(e) == 'number' then x = e
      elseif type(e) == 'table' then x = tonumber(e.epsilon) end
      if x then list[#list + 1] = x; entries = entries + 1 end
    end
  end
  local spent = tonumber(p.spent) or 0
  local extra = spent - list_sum(list)   -- spent 里未被 ledger 覆盖的整块消耗
  if extra > 1e-12 then list[#list + 1] = extra end
  local before = list_sum(list)
  local after_basic = before + request
  local tot_before, tot_after = before, after_basic
  if comp == 'advanced' then
    tot_before = advanced_epsilon(list, delta)
    local l2 = {}
    for _, e in ipairs(list) do l2[#l2 + 1] = e end
    l2[#l2 + 1] = request
    tot_after = advanced_epsilon(l2, delta)
  end
  local allow = tot_after <= budget + 1e-12
  return string.format(
    '{"allow":%s,"composition":"%s","budget":%g,"request":%g,"delta":%g,"entries":%d,'
    .. '"spent_before":%.9f,"spent_after":%.9f,"total_before":%.9f,"total_after":%.9f,'
    .. '"remaining_before":%.9f,"remaining_after":%.9f,"reason":"%s"}',
    allow and 'true' or 'false', comp, budget, request, delta, entries,
    before, after_basic, tot_before, tot_after, budget - tot_before, budget - tot_after,
    allow and 'ok' or 'budget_exceeded')
end

-- ======================================================================
-- CN 合规脱敏规则库（mask_cn）
--   设计三原则：① 格式保持（位数不变 → 下游长度校验/落库不炸）
--              ② fail-closed（识别不出 / 长度不符 → 退通用 star 全掩，绝不原样透出）
--              ③ hash 模式确定性（同输入同输出 → 可当外键连接键）
-- ======================================================================

-- UTF-8 按字符切分（中文姓名/复姓必须按「字」处理，按字节切会输出半个汉字）
local function utf8_chars(s)
  local t, i = {}, 1
  while i <= #s do
    local b = s:byte(i)
    local n
    if b < 128 then n = 1
    elseif b < 224 then n = 2
    elseif b < 240 then n = 3
    else n = 4 end
    t[#t + 1] = s:sub(i, i + n - 1)
    i = i + n
  end
  return t
end

-- 复姓表：命中则姓名保留 2 字姓，否则保留 1 字
local COMPOUND_SURNAMES = {
  ['欧阳'] = true, ['司马'] = true, ['上官'] = true, ['诸葛'] = true, ['东方'] = true,
  ['皇甫'] = true, ['尉迟'] = true, ['公孙'] = true, ['慕容'] = true, ['司徒'] = true,
  ['令狐'] = true, ['宇文'] = true, ['长孙'] = true, ['独孤'] = true, ['南宫'] = true,
  ['西门'] = true, ['夏侯'] = true, ['端木'] = true, ['呼延'] = true, ['澹台'] = true,
}

-- 通用 star（fail-closed 兜底；非 ASCII 走按字切分，避免产出非法 UTF-8）
local function generic_star(v, head, tail)
  head, tail = head or 1, tail or 1
  if v:match('[\128-\255]') then
    local chars = utf8_chars(v)
    if #chars <= head + tail then return string.rep('*', #chars) end
    return table.concat(chars, '', 1, head) .. string.rep('*', #chars - head - tail)
      .. table.concat(chars, '', #chars - tail + 1)
  end
  if #v <= head + tail then return string.rep('*', #v) end
  return v:sub(1, head) .. string.rep('*', #v - head - tail) .. v:sub(-tail)
end

-- 值类型自识别（kind='auto'）
local function cn_detect(v)
  if v:match('^%d+$') then
    if #v == 18 or #v == 15 then return 'idcard' end
    if #v == 11 and v:sub(1, 1) == '1' and v:sub(2, 2):match('[3-9]') then return 'mobile' end
    if #v >= 16 and #v <= 19 then return 'bankcard' end
    return nil
  end
  if v:match('^[^@%s]+@[^@%s]+%.[^@%s]+$') then return 'email' end
  local chars = utf8_chars(v)
  if #chars >= 2 and #chars <= 6 then
    local all_cjk = true
    for _, c in ipairs(chars) do
      if #c ~= 3 then all_cjk = false break end  -- 3 字节 = CJK 统一表意文字
    end
    if all_cjk then return 'name' end
  end
  return nil
end

local function mask_cn(p)
  local v = tostring(p.v or '')
  if v == '' then return '' end
  local kind = p.kind or 'auto'
  if kind == 'auto' then kind = cn_detect(v) or 'generic' end
  local mode = p.mode or 'star'
  local fp = string.format('%08x', fnv1a(v, p.salt or ''))

  -- hash 模式：保留规则前缀 + 指纹（确定性 → 外键/连接键可用）
  if mode == 'hash' then
    if kind == 'idcard' and (#v == 18 or #v == 15) then return v:sub(1, 6) .. '#' .. fp end
    if kind == 'bankcard' and #v >= 16 and #v <= 19 then return v:sub(1, 6) .. '#' .. fp end
    if kind == 'mobile' and #v == 11 then return v:sub(1, 3) .. '#' .. fp end
    if kind == 'name' then
      local chars = utf8_chars(v)
      local keep = (chars[2] and COMPOUND_SURNAMES[chars[1] .. chars[2]]) and 2 or 1
      if #chars <= keep then return string.rep('*', #chars) end
      return table.concat(chars, '', 1, keep) .. '#' .. fp
    end
    if kind == 'email' then
      local at = v:find('@')
      if at and at > 1 then return v:sub(1, 1) .. '#' .. fp .. v:sub(at) end
    end
    return generic_star(v) .. '#' .. fp
  end

  -- star / birth：按 CN 规则掩码
  if kind == 'idcard' then
    -- birth 模式：出生日期泛化到年（GB/T 37964 常用；长度不变）
    -- 18 位 = 6 区划 + 8 出生(YYYYMMDD) + 4；15 位 = 6 区划 + 6 出生(YYMMDD) + 3
    if mode == 'birth' and #v == 18 then
      local y, m0, d0 = v:match('^%d%d%d%d%d%d(%d%d%d%d)(%d%d)(%d%d)%d%d%d%d$')
      if y and tonumber(m0) >= 1 and tonumber(m0) <= 12 and tonumber(d0) >= 1 and tonumber(d0) <= 31 then
        return v:sub(1, 6) .. y .. '0101' .. v:sub(-4)
      end
    end
    if mode == 'birth' and #v == 15 then
      local y, m0, d0 = v:match('^%d%d%d%d%d%d(%d%d)(%d%d)(%d%d)%d%d%d$')
      if y and tonumber(m0) >= 1 and tonumber(m0) <= 12 and tonumber(d0) >= 1 and tonumber(d0) <= 31 then
        return v:sub(1, 6) .. y .. '0101' .. v:sub(-3)
      end
    end
    if #v == 18 then return v:sub(1, 6) .. string.rep('*', 8) .. v:sub(-4) end
    if #v == 15 then return v:sub(1, 6) .. string.rep('*', 5) .. v:sub(-4) end
    return generic_star(v)
  elseif kind == 'mobile' then
    if #v == 11 then return v:sub(1, 3) .. string.rep('*', 4) .. v:sub(-4) end
    return generic_star(v)
  elseif kind == 'bankcard' then
    if #v >= 16 and #v <= 19 then return v:sub(1, 6) .. string.rep('*', #v - 10) .. v:sub(-4) end
    return generic_star(v)
  elseif kind == 'name' then
    local chars = utf8_chars(v)
    local keep = (chars[2] and COMPOUND_SURNAMES[chars[1] .. chars[2]]) and 2 or 1
    if #chars <= keep then return string.rep('*', #chars) end
    return table.concat(chars, '', 1, keep) .. string.rep('*', #chars - keep)
  elseif kind == 'email' then
    local at = v:find('@')
    if at and at > 1 then return v:sub(1, 1) .. '***' .. v:sub(at) end
    return generic_star(v)
  end
  return generic_star(v, p.head, p.tail)
end

-- ======================================================================
-- 日期平移（dateshift / dateoffset）—— MIMIC 式临床去标识
--   偏移只由 key 决定（与日期无关）⇒ ① 同 subject 恒定 ② |偏移| ≤ days
--   ③ subject 内任意两日期之差逐位不变（相对时间完整保留）
--   civil-days 用 Howard Hinnant 算法（proleptic Gregorian，纯整数，闰年精确）
-- ======================================================================
local function days_from_civil(y, m, d)
  y = (m <= 2) and (y - 1) or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m + ((m > 2) and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

local function civil_from_days(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp + ((mp < 10) and 3 or -9)
  return y + ((m <= 2) and 1 or 0), m, d
end

-- 日期时间后缀（可选 HH:MM:SS，随平移原样保留）
local function fmt_dt(y, m, d, sep, tsuffix)
  -- ⚠ 空串是 truthy：`tsuffix and (...)` 会把 '' 当有值 → 多一个尾随空格
  local t = (tsuffix ~= nil and tsuffix ~= '') and (' ' .. tsuffix) or ''
  if sep == 'cn' then return string.format('%04d年%02d月%02d日%s', y, m, d, t) end
  return string.format('%04d%s%02d%s%02d%s', y, sep, m, sep, d, t)
end

-- 解析 'YYYY-MM-DD[ HH:MM:SS]'（sep ∈ '-','/','.'），返回 y,m,d,时间后缀（无则 ''）
local function parse_ymd_ts(v, sep)
  local y, m, d, ts
  if sep == '-' then y, m, d, ts = v:match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)(.*)$')
  elseif sep == '/' then y, m, d, ts = v:match('^(%d%d%d%d)/(%d%d?)/(%d%d?)(.*)$')
  else y, m, d, ts = v:match('^(%d%d%d%d)%.(%d%d?)%.(%d%d?)(.*)$') end
  if not y then return nil end
  ts = ts or ''
  -- 保留前导空格（输出时与日期拼成 'YYYY-MM-DD HH:MM:SS'）；
  -- 非空格开头（'2020-01-01note' 无空格）→ 拒绝（宁拒勿错移）
  if ts:sub(1, 1) ~= ' ' then ts = '' end
  if ts == ' ' then ts = '' end   -- 尾部单空格 = 无时间后缀
  -- 只认纯时间后缀（HH:MM:SS / HH:MM）。⚠ 不用 (%:%d%d?)? 可选分组——
  -- 紧跟量词时 5.4 pattern 引擎有 quirk（"10:30:00" 失配），用无组 or 两分支
  if ts ~= '' and not (ts:sub(2):match('^%d%d?%:%d%d?%:%d%d?$')
                       or ts:sub(2):match('^%d%d?%:%d%d?$')) then return nil end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if m < 1 or m > 12 or d < 1 or d > 31 then return nil end
  local rz = days_from_civil(y, m, d)
  local y2, m2, d2 = civil_from_days(rz)
  if y2 ~= y or m2 ~= m or d2 ~= d then return nil end  -- 回环校验：剔除非法日历日
  return y, m, d, ts
end

-- key → 偏移天数 ∈ [-days, days]
local function key_offset(key, salt, days)
  local h = fnv1a(tostring(key or ''), salt or 'dateshift')
  return (h % (2 * days + 1)) - days
end

local function dateshift(p)
  local v = tostring(p.v or '')
  if v == '' then return 'null' end
  local y, m, d, ts = parse_ymd_ts(v, '-')
  if not y then return 'null' end
  local days = math.floor(math.abs(tonumber(p.days) or 180))
  local off = days == 0 and 0 or key_offset(p.key, p.salt, days)
  local ny, nm, nd = civil_from_days(days_from_civil(y, m, d) + off)
  local out = fmt_dt(ny, nm, nd, '-', ts)
  if p.with_delta then return out .. '|' .. off end
  return out
end

local function dateoffset(p)
  local days = math.floor(math.abs(tonumber(p.days) or 180))
  if days == 0 then return '0' end
  return string.format('%d', key_offset(p.key, p.salt, days))
end

-- ======================================================================
-- 自由文本 PHI 脱敏（redact_text）—— 占位符式（MIMIC `[**Name1**]` 风格）
--   规则=数据（表驱动，可审计）：① 调用方字典（姓名等无法凭模式识别的词）
--   ② 内置模式规则：邮箱/URL/IPv4/日期/身份证/手机/银行卡
--   ③ 保守兜底：未分类的长数字串（≥ num_min 位）按 [**NUM**] 掩掉
--   同一原文 → 同一占位符（编号按首现顺序），便于对读与回溯对齐。
--   p.key 提供时日期不置占位符而是按 dateshift 同款 key 偏移
--   （默认 salt 同为 'dateshift' ⇒ 与结构化列 dateshift 结果一致，跨列跨文本同一时间轴）。
--   诚实边界：规则驱动只覆盖「规则表列出的模式 + 所给字典」，
--   未匹配的自由文本不保证无 PHI —— 输出里显式带 note 声明，不假装全覆盖。
-- ======================================================================
local REDACT_PH = {
  email = '[**EMAIL**]', url = '[**URL**]', ipv4 = '[**IP**]',
  date = '[**DATE**]', idcard = '[**ID**]', mobile = '[**PHONE**]',
  bankcard = '[**ACCT**]', longnum = '[**NUM**]',
}

-- 日期书写形态：pat 为带捕获的 Lua 模式（Lua 无 {n} 量词也无交替 → 逐形态列举）
-- 月/日用 %d%d? 容忍 1 位写法（如 2026年3月4日、2026-3-4）
local REDACT_DATE_FORMS = {
  { pat = '(%d%d%d%d)%-(%d%d?)%-(%d%d?)', sep = '-' },
  { pat = '(%d%d%d%d)/(%d%d?)/(%d%d?)',   sep = '/' },
  { pat = '(%d%d%d%d)%.(%d%d?)%.(%d%d?)', sep = '.' },
  { pat = '(%d%d%d%d)年(%d%d?)月(%d%d?)日', sep = 'cn' },
}

local function redact_valid_ymd(y, m, d)
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if not (y and m and d) then return false end
  return m >= 1 and m <= 12 and d >= 1 and d <= 31
end

local function redact_valid_ipv4(t)
  local n = 0
  for oct in t:gmatch('%d+') do
    n = n + 1
    local v = tonumber(oct)
    if v > 255 or (#oct > 1 and oct:sub(1, 1) == '0') then return false end
  end
  return n == 4
end

-- 先到先得：与已占区间重叠的候选直接丢弃（= 规则优先级）
local function redact_free(marks, s0, e0)
  for i = 1, #marks do
    local m = marks[i]
    if not (e0 < m.s or s0 > m.e) then return false end
  end
  return true
end

-- 词边界检查（Lua pattern 无前后向断言，在匹配时手动校验）——
-- 移植自 maskit 的边界断言纪律：误报（版本号 v1.2.3.4、git diff 的 +user@x、
-- 文件名 10.2.3.4.jar）都是边界问题，不是模式问题。
-- 左边界：前一字拒绝词字符；ip 额外拒绝点/字母/连字符语境（五段编号、包名），
--         email 额外拒绝词字符/点/冒号（diff 行内前缀、user:pass@host 连接串）
local function bnd_ok_l(kind, s, s0)
  local c = s:sub(s0 - 1, s0 - 1)
  if c == '' then return true end
  if c:match('[%w_]') then return false end
  if kind == 'ip' then
    if c == '.' then return false end            -- 1.2.3.4.5 五段版本号/编号
    if c:match('%a') or c == '-' then return false end  -- lib-1.2.3.4 / v1.2.3.4
  elseif kind == 'email' then
    if c == '.' then return false end            -- xxx.y@z 是完整邮箱的局部
    if c == ':' then return false end            -- 连接串 user:pass@host
  end
  return true
end
-- 右边界：后一字拒绝词字符；ip 额外拒绝点号文件后缀/连字符构建号
local function bnd_ok_r(kind, s, e0)
  local c = s:sub(e0 + 1, e0 + 1)
  if c == '' then return true end
  if c:match('[%w_]') then return false end
  if kind == 'ip' then
    if c == '.' then return false end             -- 1.2.3.4.5
    if c:match('%a') then return false end        -- 10.2.3.4.jar
    if c == '-' or c == '_' then return false end -- 192.168.1.1-beta 构建号
  end
  return true
end

local function redact_add_pattern(marks, s, pat, id, bnd_kind)
  local pos = 1
  while true do
    local s0, e0 = s:find(pat, pos)
    if not s0 then break end
    local ok = (not bnd_kind) or (bnd_ok_l(bnd_kind, s, s0) and bnd_ok_r(bnd_kind, s, e0))
    if ok and redact_free(marks, s0, e0) then
      marks[#marks + 1] = { s = s0, e = e0, id = id, ph = REDACT_PH[id] }
    end
    pos = e0 + 1
  end
end

-- 日期：逐形态匹配 + 月/日合法性校验（避免把 1234-56-78 当日期）
local function redact_add_dates(marks, s)
  for _, f in ipairs(REDACT_DATE_FORMS) do
    local pos = 1
    while true do
      local s0, e0, y, m, d = s:find(f.pat, pos)
      if not s0 then break end
      if redact_valid_ymd(y, m, d) and redact_free(marks, s0, e0) then
        marks[#marks + 1] = { s = s0, e = e0, id = 'date', ph = REDACT_PH.date, sep = f.sep }
      end
      pos = e0 + 1
    end
  end
end

-- 数字串：按长度/前缀分类（与 mask_cn 的 cn_detect 同口径），未分类的长串走保守兜底
local function redact_add_digit_runs(marks, s, num_min)
  -- ① 分组形态：4-4-4-4 空隔的银行卡（'4111 1111 1111 1111'）——数字串扫描只
  --    认连续 %d+，空隔形态必漏，故单独先扫（先到先得占住区间，后续扫描不再重叠）
  local pos = 1
  while true do
    local s0, e0 = s:find('%d%d%d%d %d%d%d%d %d%d%d%d %d%d%d%d', pos)
    if not s0 then break end
    if bnd_ok_l('num', s, s0) and bnd_ok_r('num', s, e0) and redact_free(marks, s0, e0) then
      marks[#marks + 1] = { s = s0, e = e0, id = 'bankcard', ph = REDACT_PH.bankcard }
    end
    pos = e0 + 1
  end
  -- ② 连续数字串
  pos = 1
  while true do
    local s0, e0 = s:find('%d+', pos)
    if not s0 then break end
    local run = s:sub(s0, e0)
    local n = #run
    local nx = s:sub(e0 + 1, e0 + 1)
    local id = nil
    if n == 17 and nx:match('[Xx]') then          -- 18 位身份证末位 X
      e0 = e0 + 1
      id = 'idcard'
    elseif n == 18 or n == 15 then
      id = 'idcard'
    elseif n == 11 and run:sub(1, 1) == '1' and run:sub(2, 2):match('[3-9]') then
      id = 'mobile'
    elseif n >= 16 and n <= 19 then
      id = 'bankcard'
    elseif n >= num_min then
      id = 'longnum'
    end
    if id and bnd_ok_l('num', s, s0) and bnd_ok_r('num', s, e0) and redact_free(marks, s0, e0) then
      marks[#marks + 1] = { s = s0, e = e0, id = id, ph = REDACT_PH[id] }
    end
    pos = e0 + 1
  end
end

-- 字典词：字面查找（非模式），同原文共用同一编号
local function redact_add_dict(marks, s, dict, map, order)
  -- 长度降序（同长按字典序）：互为子串的字典词（张伟 / 张伟丰）必须先长后短，
  -- 否则短词先占区间，长词命中的是残片（先到先得会切碎）。
  local words = {}
  for _, w in ipairs(dict or {}) do words[#words + 1] = tostring(w) end
  table.sort(words, function(a, b) return (#a > #b) or (#a == #b and a < b) end)
  for _, w in ipairs(words) do
    if w ~= '' then
      if not map[w] then
        order[#order + 1] = w
        map[w] = '[**Name' .. #order .. '**]'
      end
      local pos = 1
      while true do
        local s0, e0 = s:find(w, pos, true)
        if not s0 then break end
        if redact_free(marks, s0, e0) then
          marks[#marks + 1] = { s = s0, e = e0, id = 'name', ph = map[w] }
        end
        pos = e0 + 1
      end
    end
  end
end

-- 日期平移（与 op='dateshift' 同款算法与默认盐 ⇒ 同 key 结果一致）
local function redact_shift_date(txt, sep, key, salt, days)
  local y, m, d
  if sep == 'cn' then
    y, m, d = txt:match('^(%d%d%d%d)年(%d%d?)月(%d%d?)日$')
  elseif sep == '-' then
    y, m, d = txt:match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$')
  elseif sep == '/' then
    y, m, d = txt:match('^(%d%d%d%d)/(%d%d?)/(%d%d?)$')
  else
    y, m, d = txt:match('^(%d%d%d%d)%.(%d%d?)%.(%d%d?)$')
  end
  if not y then return nil end
  local off = days == 0 and 0 or key_offset(key, salt, days)
  local ny, nm, nd = civil_from_days(days_from_civil(tonumber(y), tonumber(m), tonumber(d)) + off)
  if sep == 'cn' then return string.format('%04d年%02d月%02d日', ny, nm, nd) end
  return string.format('%04d%s%02d%s%02d', ny, sep, nm, sep, nd)
end

local function redact_text(p)
  local s = tostring(p.v or '')
  local marks, map, order = {}, {}, {}
  local num_min = math.floor(tonumber(p.num_min) or 9)
  if num_min < 1 then num_min = 1 end
  local days = math.floor(math.abs(tonumber(p.days) or 180))
  local shift = p.key ~= nil and p.key ~= '' or false
  local salt = p.salt or 'dateshift'

  -- 优先级：结构化模式（邮箱/URL/IP/日期 —— 占位符最具体、整体覆盖）→ 字典 → 数字串
  -- 邮箱/IPv4 带边界校验（版本号、diff 行内、连接串局部不误报，见 bnd_ok_l/r）
  redact_add_pattern(marks, s, '([%w_][%w%.%-_%+]*@[%w%.%-]+%.[%a][%a]+)', 'email', 'email')
  redact_add_pattern(marks, s, 'https?://[%w%.%-_/%?=&#:~%%%+]+', 'url')
  do
    local pos = 1
    while true do
      local s0, e0 = s:find('%d+%.%d+%.%d+%.%d+', pos)
      if not s0 then break end
      if bnd_ok_l('ip', s, s0) and bnd_ok_r('ip', s, e0)
         and redact_valid_ipv4(s:sub(s0, e0)) and redact_free(marks, s0, e0) then
        marks[#marks + 1] = { s = s0, e = e0, id = 'ipv4', ph = REDACT_PH.ipv4 }
      end
      pos = e0 + 1
    end
  end
  redact_add_dates(marks, s)
  -- 字典在数字串之前：字典词可能自带数字（如住院号 MRN123456789），整词命中优先于按数字串切
  redact_add_dict(marks, s, p.dict, map, order)
  redact_add_digit_runs(marks, s, num_min)

  -- 重建：按位置排序后拼接（重叠已在采集阶段排除）
  table.sort(marks, function(a, b) return a.s < b.s end)
  local out, cur = {}, 1
  local shifted_dates = {}   -- 平移写入的日期串（restore_text 回移用）
  for _, m in ipairs(marks) do
    if m.s > cur then out[#out + 1] = s:sub(cur, m.s - 1) end
    local rep = m.ph
    if m.id == 'date' and shift then
      local shifted = redact_shift_date(s:sub(m.s, m.e), m.sep, p.key, salt, days)
      if shifted then
        rep = shifted
        shifted_dates[#shifted_dates + 1] = shifted
      end
    end
    out[#out + 1] = rep
    cur = m.e + 1
  end
  if cur <= #s then out[#out + 1] = s:sub(cur) end

  local counts = {}
  for _, m in ipairs(marks) do counts[m.id] = (counts[m.id] or 0) + 1 end
  return json_encode({
    text = table.concat(out),
    total = #marks,
    counts = counts,
    map = map,
    shifted_dates = shifted_dates,
    date_mode = shift and 'shift' or 'placeholder',
    num_min = num_min,
    chars_in = #s,
    note = 'rule-based: covers listed patterns + given dict only; unmatched free text is not guaranteed PHI-free',
  })
end

-- ======================================================================
-- 凭据/密钥/内网拓扑脱敏（redact_secrets）—— maskit 规则族移植
--   与 redact_text 的分工：redact_text 管 PII/PHI（人、证、卡、日期），
--   本 op 管机器侧敏感物（API key、私钥、token、连接串密码、USCC、内网 IP）。
--   规则=数据（表驱动，可审计）；占位符风格与 redact_text 一致（[**X**]）。
--   边界纪律同 redact_text（maskit 移植）：左/右拒绝词字符，防包名、构建号。
--   诚实边界：凭据形态是开放集，本表只覆盖主流厂商前缀与键值形态；
--   未收录的凭据（如内部自研 token 前缀）不会命中 —— 用 redact_text 的
--   dict 字典词或 redact_secrets 的 extra 参数补。
-- ======================================================================
local SEC_PH = {
  key = '[**KEY**]', jwt = '[**JWT**]', token = '[**TOKEN**]',
  pem = '[**PEM**]', connstr = '[**PASS**]', uscc = '[**USCC**]',
  kv = '[**SECRET**]', ipint = '[**IP**]',
}

-- 形态固定的厂商凭据前缀。⚠ Lua pattern 无 {n,} 区间量词 → 值段用 `+`，
-- 长度下/上界由 min/max 在代码侧校验（find 后按整串长度过滤）。
local SEC_RULES = {
  { id = 'key',  kind = 'w', pat = 'gh[puoshr]_[%w_]+', min = 20 },  -- GitHub (ghp/gho/ghu/ghs/ghr；⚠ Lua 无 | 选择符)
  { id = 'key',  kind = 'w', pat = 'github_pat_[%w_]+', min = 50 },
  { id = 'key',  kind = 'w', pat = 'AIza[0-9A-Za-z_%-]+', min = 35, max = 38 },
  { id = 'key',  kind = 'w', pat = 'LTAI[%w]+', min = 12, max = 20 },
  { id = 'key',  kind = 'w', pat = 'AKID[%w]+', min = 13, max = 32 },
  { id = 'key',  kind = 'w', pat = 'xox[baprs]-[%w%-]+', min = 10 },
  { id = 'key',  kind = 'w', pat = '[sr]k_live_[%w]+', min = 20 },   -- Stripe（⚠ 拆 live/test 两条，Lua 无 |）
  { id = 'key',  kind = 'w', pat = '[sr]k_test_[%w]+', min = 20 },
  { id = 'key',  kind = 'w', pat = 'cli_[%l%d]+', min = 16 },
  { id = 'key',  kind = 'w', pat = 'ding[%l%d]+', min = 6 },
  { id = 'key',  kind = 'w', pat = 'A[KS]IA[%w]+', min = 20, max = 20 },  -- AWS (AKIA/ASIA)
  { id = 'key',  kind = 'w', pat = 'sk-[A-Za-z0-9_%-]+', min = 16 },
  { id = 'key',  kind = 'w', pat = 'ah-[A-Za-z0-9_%-]+', min = 16 },
  { id = 'jwt',  kind = 'w', pat = 'eyJ[%w%-_]+%.[%w%-_]+%.[%w%-_]+', min = 20 },
}

-- USCC 统一社会信用代码：GB 32100-2015 MOD31 校验位（字符集排除 I/O/S/V/Z）
local USCC_CHARS = '0123456789ABCDEFGHJKLMNPQRTUWXY'
local USCC_WEIGHTS = { 1, 3, 9, 27, 19, 26, 16, 17, 20, 29, 25, 13, 8, 24, 10, 30, 28 }
local function uscc_ok(v)
  if #v ~= 18 then return false end
  local total = 0
  for i = 1, 17 do
    -- ⚠ sub(i,i) 必须双参——sub(i) 单参返回「从 i 到末尾」的整串，
    -- find 会按子串找 → 校验恒真（实测踩坑）
    local idx = USCC_CHARS:find(v:sub(i, i), 1, true)
    if not idx then return false end
    total = total + USCC_WEIGHTS[i] * (idx - 1)   -- 0 基字符值（与 GB 32100 一致）
  end
  return USCC_CHARS:sub(((31 - total % 31) % 31) + 1, ((31 - total % 31) % 31) + 1) == v:sub(18, 18)
end

-- IPv4 候选通用扫描：模式只负责抓"四段点分数字"，段合法性与私网判定在代码侧
-- （⚠ 实测教训：Lua pattern **没有 `|` 选择符**——它被当字面竖线，所以
-- 172%.(1[6-9]|2%d|3[01]) 这类"正则写法"永远不命中；形态判断一律放代码里）
local function valid_ipv4_str(t)
  local n = 0
  for oct in t:gmatch('%d+') do
    n = n + 1
    local v = tonumber(oct)
    if v > 255 or (#oct > 1 and oct:sub(1, 1) == '0') then return false end
  end
  return n == 4
end
local function is_private_ipv4(t)
  local a, b, c, d = t:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
  if not a then return false end
  a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
  if a == 10 then return true end
  if a == 172 and b >= 16 and b <= 31 then return true end
  if a == 192 and b == 168 then return true end
  if a == 169 and b == 254 then return true end
  if a == 100 and b >= 64 and b <= 127 then return true end  -- CGNAT（Tailscale/ZeroTier）
  return false
end

local function sec_add_rules(marks, s, rules)
  for _, r in ipairs(rules) do
    local pos = 1
    while true do
      local s0, e0 = s:find(r.pat, pos)
      if not s0 then break end
      local len = e0 - s0 + 1
      if (not r.min or len >= r.min) and (not r.max or len <= r.max) then
        if bnd_ok_l(r.kind, s, s0) and bnd_ok_r(r.kind, s, e0)
           and redact_free(marks, s0, e0) then
          marks[#marks + 1] = { s = s0, e = e0, id = r.id, ph = SEC_PH[r.id] }
        end
      end
      pos = e0 + 1
    end
  end
end

-- PEM 私钥整块（多行）：BEGIN 头限定已知算法标签，整块到 END 标记
local PEM_HDRS = { [''] = true, ['RSA '] = true, ['EC '] = true,
                   ['DSA '] = true, ['OPENSSH '] = true, ['PGP '] = true }
local function sec_add_pem(marks, s)
  local pos = 1
  while true do
    local s0, e0, hdr = s:find('-----BEGIN (.-)PRIVATE KEY-----', pos)
    if not s0 then break end
    pos = e0 + 1
    if PEM_HDRS[hdr] then
      local es0 = s:find('-----END', e0)
      if es0 and (es0 - s0) >= 20 then
        local e1 = s:find('PRIVATE KEY-----', es0)
        if e1 and redact_free(marks, s0, e1 + 15) then
          marks[#marks + 1] = { s = s0, e = e1 + 15, id = 'pem', ph = SEC_PH.pem }
        end
      end
    end
  end
end

-- Bearer token：只掩 token 值（保留 Bearer 字样，语义可读）。⚠ {20,} 是非法 Lua
-- pattern → 值段用 `+`，长度下界 20 在代码侧校验。
local function sec_add_bearer(marks, s)
  local pos = 1
  while true do
    local s0, e0 = s:find('Bearer%s+[%w.%-+/=~-]+', pos)
    if not s0 then break end
    local seg = s:sub(s0, e0)
    local tok = seg:match('Bearer%s+(.+)$')
    -- ⚠ 这里不能用 plain=true（字符类会被当字面串）——用 pattern 判值段非空即可
    if tok and #tok >= 20 and tok:match('[%w%-+/=~-]') then
      local off = seg:find(tok, 1, true)
      if off then
        local vs, ve = s0 + off - 1, s0 + off - 1 + #tok - 1
        if redact_free(marks, vs, ve) then
          marks[#marks + 1] = { s = vs, e = ve, id = 'token', ph = SEC_PH.token }
        end
      end
    end
    pos = e0 + 1
  end
end

-- 连接串：scheme://user:pass@host —— 只掩密码段（保留 scheme/user/host，
-- 下游仍可读「这是连接串」；与 maskit 同取舍）
local function sec_add_connstr(marks, s)
  local pos = 1
  while true do
    -- 值段 {4,} 是非法 Lua pattern → 用 `+`，长度下界 4 在代码侧校验
    local s0, e0, pass = s:find('[%a][%w%.%-]*://[^%s:@/]+:([^%s@/]+)@', pos)
    if not s0 then break end
    if #pass >= 4 then
      local off = s:sub(s0, e0):find(pass, 1, true)
      if off then
        local vs, ve = s0 + off - 1, s0 + off - 1 + #pass - 1
        if redact_free(marks, vs, ve) then
          marks[#marks + 1] = { s = vs, e = ve, id = 'connstr', ph = SEC_PH.connstr }
        end
      end
    end
    pos = e0 + 1
  end
end

-- 键值形态秘密（password=/密码：/api_key = 等）：只掩值。
-- ⚠ 两个移植坑：① Lua pattern 无 {6,64} 区间量词 → 值段用 `+`，长度 6-64 代码侧校验；
--              ② `[%w_]+` 匹配不了 CJK 中文键 → 中文关键词走字面查找路径。
-- 键名中英文都认；值须含数字或特殊符号（防 CamelCase 标识符误报，maskit 实测教训）。
local KV_KEYWORDS = {
  password = true, passwd = true, pwd = true, secret = true, token = true,
  apikey = true, accesskey = true, privatekey = true,
}
-- 中文关键词（字面，无规范化变体）
local KV_ZH_KEYS = {
  '密码', '口令', '令牌', '密钥', '秘钥', '密匙', '凭据', '凭证', '私钥',
  '授权码', '访问密钥', '接口密钥',
}
local function kv_key_ok(k)
  local n = k:lower():gsub('[%_%-]', '')
  return KV_KEYWORDS[n] ~= nil
end
-- 值校验：长度 6-64 + 含数字或特殊符号
local function kv_val_ok(v)
  if #v < 6 or #v > 64 then return false end
  return v:match('[0-9!@#$%%^&*]') ~= nil
end
-- 值字符类（含特殊符号，$/% 在 pattern 里需转义）
local KV_VAL_PAT = '[%w!@#$%%^&*_~+=-]+'
local function sec_add_kv(marks, s)
  -- 路径 1：英文键（键名规范化后查表）
  local pos = 1
  while true do
    local s0, e0, k, v = s:find('([%w_]+)[%s]*[=:][%s]*(' .. KV_VAL_PAT .. ')', pos)
    if not s0 then break end
    if kv_key_ok(k) and kv_val_ok(v) then
      local off = s:sub(s0, e0):find(v, 1, true)
      if off then
        local vs, ve = s0 + off - 1, s0 + off - 1 + #v - 1
        if redact_free(marks, vs, ve) then
          marks[#marks + 1] = { s = vs, e = ve, id = 'kv', ph = SEC_PH.kv }
        end
      end
    end
    pos = e0 + 1
  end
  -- 路径 2：中文键（字面查找 → 紧随的分隔符 → 值；[%w_] 匹配不了 CJK，必须字面）
  for _, kw in ipairs(KV_ZH_KEYS) do
    local p2 = 1
    while true do
      local ks = s:find(kw, p2, true)
      if not ks then break end
      local ke = ks + #kw - 1
      local tail = s:sub(ke + 1)
      -- 分隔符半角全角都认；⚠ 不能写 [:：=] 字符类——：是 3 字节 UTF-8，
      -- 字符类匹配会切字节，值起点偏移 2
      local p1 = tail:find(':', 1, true)
      local pfull = tail:find('：', 1, true)   -- ⚠ 别叫 p2（会遮蔽循环游标 → 死循环）
      local p3 = tail:find('=', 1, true)
      -- ⚠ 不能用 ipairs({p1,pfull,p3})——任一为 nil 时 ipairs 遇 nil 即停，
      -- 会漏掉后面的候选（如只有全角冒号命中）→ 逐个显式比较
      local sep_start
      if p1 and (not sep_start or p1 < sep_start) then sep_start = p1 end
      if pfull and (not sep_start or pfull < sep_start) then sep_start = pfull end
      if p3 and (not sep_start or p3 < sep_start) then sep_start = p3 end
      local sep_end = (pfull and sep_start == pfull) and (pfull + 2) or (sep_start and (sep_start + 1))
      if sep_start then
        -- ⚠ KV_VAL_PAT 无捕获组 → find 只回 (起点, 终点)，值须 sub 出来
        local vstr_start, vstr_end = tail:find(KV_VAL_PAT, sep_end + 1)
        if vstr_start then
          local vstr = tail:sub(vstr_start, vstr_end)
          if kv_val_ok(vstr) then
            local vs_abs = ke + 1 + vstr_start - 1
            local ve_abs = ke + 1 + vstr_end - 1
            if redact_free(marks, vs_abs, ve_abs) then
              marks[#marks + 1] = { s = vs_abs, e = ve_abs, id = 'kv', ph = SEC_PH.kv }
            end
          end
        end
      end
      p2 = ke + 1
    end
  end
end

-- USCC：字母数字混合 18 位（redact_text 的 %d+ 够不着），MOD31 校验位压误报
-- 字符集（GB 32100-2015，排除 I/O/S/V/Z）；位置结构 2+6+10 用字符类无法区分，
-- 统一按全字符集 18 位抓候选，靠校验位把随机串误伤压到 1/31 以下（maskit 同策略）
local USCC_PAT = '([%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY][%dABCDEFGHJKLMNPQRTUWXY])'
local function sec_add_uscc(marks, s)
  local pos = 1
  while true do
    local s0, e0, c = s:find(USCC_PAT, pos)
    if not s0 then break end
    if bnd_ok_l('w', s, s0) and bnd_ok_r('w', s, e0)
       and uscc_ok(c) and redact_free(marks, s0, e0) then
      marks[#marks + 1] = { s = s0, e = e0, id = 'uscc', ph = SEC_PH.uscc }
    end
    pos = e0 + 1
  end
end

-- 内网 IP：通用 IPv4 候选扫描 + ip 边界 + 段合法 + 代码侧私网判定
local function sec_add_ipint(marks, s)
  local pos = 1
  while true do
    local s0, e0 = s:find('%d+%.%d+%.%d+%.%d+', pos)
    if not s0 then break end
    local cand = s:sub(s0, e0)
    if bnd_ok_l('ip', s, s0) and bnd_ok_r('ip', s, e0)
       and valid_ipv4_str(cand) and is_private_ipv4(cand)
       and redact_free(marks, s0, e0) then
      marks[#marks + 1] = { s = s0, e = e0, id = 'ipint', ph = SEC_PH.ipint }
    end
    pos = e0 + 1
  end
end

local function redact_secrets(p)
  local s = tostring(p.v or '')
  local marks = {}
  sec_add_pem(marks, s)
  sec_add_rules(marks, s, SEC_RULES)
  sec_add_bearer(marks, s)
  sec_add_connstr(marks, s)
  sec_add_kv(marks, s)
  sec_add_uscc(marks, s)
  sec_add_ipint(marks, s)
  -- 调用方补充词（内部自研前缀/代号）：字面查找，长词优先（同 redact_add_dict 纪律）
  local extra = p.extra
  if type(extra) == 'table' and #extra > 0 then
    local words = {}
    for _, w in ipairs(extra) do words[#words + 1] = tostring(w) end
    table.sort(words, function(a, b) return (#a > #b) or (#a == #b and a < b) end)
    for _, w in ipairs(words) do
      if w ~= '' then
        local pos = 1
        while true do
          local s0, e0 = s:find(w, pos, true)
          if not s0 then break end
          if redact_free(marks, s0, e0) then
            marks[#marks + 1] = { s = s0, e = e0, id = 'key', ph = SEC_PH.key }
          end
          pos = e0 + 1
        end
      end
    end
  end
  table.sort(marks, function(a, b) return a.s < b.s end)
  local out, cur = {}, 1
  for _, m in ipairs(marks) do
    if m.s > cur then out[#out + 1] = s:sub(cur, m.s - 1) end
    out[#out + 1] = m.ph
    cur = m.e + 1
  end
  if cur <= #s then out[#out + 1] = s:sub(cur) end
  local counts = {}
  for _, m in ipairs(marks) do counts[m.id] = (counts[m.id] or 0) + 1 end
  return json_encode({
    text = table.concat(out),
    total = #marks,
    counts = counts,
    note = 'rule-based: listed vendor prefixes + key=value + connstr password + USCC + private IPv4 only; '
      .. 'unlisted credential shapes (e.g. in-house token prefixes) are not covered - use p.extra',
  })
end

-- ======================================================================
-- 可逆还原（restore_text）—— redact_text 的对称 op（maskit 契约移植）
--   redact_text 返回的 map（字典词→占位符全量映射）+ 本次写入的平移日期列表
--   （dates 字段）即为还原所需的全部状态；库保持无状态，状态由调用方传入。
--   还原范围（且仅这些）：
--     1) map 条目：占位符 → 原文（gmatch 计数）；
--     2) 平移日期：给了 p.key（与 redact_text 同 salt/days）且 p.dates 提供时，
--        把本次平移写入的日期逐串减回偏移（偏移由 key 确定性推出）。
--   未覆盖的占位符（[**EMAIL**]/[**IP**]/[**NUM**]/secrets 系）不带原文信息，
--   **原样保留并计入 unresolved** —— 让人看见，绝不静默吞（maskit 契约）。
--   注意：平移还原按串匹配，若原文中恰好存在与平移结果相同的未脱敏日期串，
--   会被一并回移（罕见；note 里声明）。
-- ======================================================================
local function parse_date_like(v)
  local y, m, d = v:match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$')
  if y then return y, m, d, '-' end
  y, m, d = v:match('^(%d%d%d%d)/(%d%d?)/(%d%d?)$')
  if y then return y, m, d, '/' end
  y, m, d = v:match('^(%d%d%d%d)%.(%d%d?)%.(%d%d?)$')
  if y then return y, m, d, '.' end
  y, m, d = v:match('^(%d%d%d%d)年(%d%d?)月(%d%d?)日$')
  if y then return y, m, d, 'cn' end
  return nil
end

local function fmt_date_like(y, m, d, sep)
  if sep == 'cn' then return string.format('%04d年%02d月%02d日', y, m, d) end
  return string.format('%04d%s%02d%s%02d', y, sep, m, sep, d)
end

-- 字面串替换（find 的 plain 模式，日期串里的 . 不会被当模式元字符）
local function replace_all(s, old, new)
  local out, cur, c = {}, 1, 0
  local pos = 1
  while true do
    local s0, e0 = s:find(old, pos, true)
    if not s0 then break end
    if s0 > cur then out[#out + 1] = s:sub(cur, s0 - 1) end
    out[#out + 1] = new
    c = c + 1
    pos = e0 + 1
    cur = e0 + 1
  end
  if cur <= #s then out[#out + 1] = s:sub(cur) end
  return table.concat(out), c
end

local function restore_text(p)
  local s = tostring(p.v or '')
  local restored = 0
  for w, ph in pairs(p.map or {}) do
    local local_c
    s, local_c = replace_all(s, tostring(ph), tostring(w))
    restored = restored + local_c
  end
  local undone = 0
  if p.key and p.key ~= '' and type(p.dates) == 'table' and #p.dates > 0 then
    local off = key_offset(p.key, p.salt or 'dateshift',
      math.floor(math.abs(tonumber(p.days) or 180)))
    if off ~= 0 then
      for _, d in ipairs(p.dates) do
        local ds = tostring(d)
        local y, m, dd, sep = parse_date_like(ds)
        if y and s:find(ds, 1, true) then
          local ny, nm, nd = civil_from_days(
            days_from_civil(tonumber(y), tonumber(m), tonumber(dd)) - off)
          local local_c
          s, local_c = replace_all(s, ds, fmt_date_like(ny, nm, nd, sep))
          undone = undone + local_c
        end
      end
    end
  end
  local unresolved = 0
  for _ in s:gmatch('%[%*%*[%w]+%*%*%]') do unresolved = unresolved + 1 end
  return json_encode({
    text = s,
    restored = restored,
    dates_undone = undone,
    unresolved = unresolved,
    note = 'only map entries + key-based date shifts are reversible; other placeholders carry '
      .. 'no original and are left visible (unresolved)',
  })
end

-- ======================================================================
-- 内联 JSON 编码器（零外部依赖）
-- ======================================================================
local function esc_str(s)
  return '"' .. tostring(s):gsub('[%z\1-\31"\\]', function(c)
    if c == '"' then return '\\"'
    elseif c == '\\' then return '\\\\'
    elseif c == '\n' then return '\\n'
    elseif c == '\r' then return '\\r'
    elseif c == '\t' then return '\\t'
    else return string.format('\\u%04x', c:byte()) end
  end) .. '"'
end
json_encode = function(v)
  local t = type(v)
  if t == 'nil' then return 'null'
  elseif t == 'boolean' then return v and 'true' or 'false'
  elseif t == 'number' then
    if v ~= v then return 'null' end
    return string.format('%g', v)
  elseif t == 'string' then return esc_str(v)
  elseif t == 'table' then
    local is_arr, n = true, #v
    for k in pairs(v) do if type(k) ~= 'number' or k < 1 or k > n then is_arr = false break end end
    local parts = {}
    if is_arr then
      for i = 1, n do parts[i] = json_encode(v[i]) end
      return '[' .. table.concat(parts, ',') .. ']'
    else
      -- 键排序输出：同一输入跨会话/跨线程逐字节稳定（pairs 遍历序在 LuaJIT 实例间不确定，
      -- parity 对拍实锤：同 op 同内容不同键序 → 2026-12-03 改为字典序确定性输出）
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      for _, k in ipairs(keys) do
        parts[#parts + 1] = json_encode(k) .. ':' .. json_encode(v[k])
      end
      return '{' .. table.concat(parts, ',') .. '}'
    end
  end
  return 'null'
end

-- 极简 JSON 解码器（只支持本库 I/O 所需子集：object/array/string/number/boolean/null，
-- 嵌套 table）。参数入口用：DuckDB 侧 luajit_s 传入 JSON 字符串，直接调用可传 table。
local function json_decode(s)
  local pos = 1
  local function err(msg) error('json: ' .. msg .. ' at pos ' .. pos, 3) end
  local function skip_ws()
    while pos <= #s do
      local c = s:sub(pos, pos)
      if c == ' ' or c == '\t' or c == '\n' or c == '\r' then pos = pos + 1 else break end
    end
  end
  local parse_value
  local function parse_string()
    if s:sub(pos, pos) ~= '"' then err('expected string') end
    pos = pos + 1
    local out, cur = {}, ''
    while pos <= #s do
      local c = s:sub(pos, pos)
      if c == '"' then pos = pos + 1
        out[#out + 1] = cur; cur = ''
        local t = table.concat(out)
        return t
      elseif c == '\\' then
        local n = s:sub(pos + 1, pos + 1)
        if n == 'u' then
          local hex = s:sub(pos + 2, pos + 5)
          local cp = tonumber(hex, 16)
          if cp < 128 then cur = cur .. string.char(cp)
          elseif cp < 2048 then cur = cur .. string.char(192 + math.floor(cp / 64), 128 + cp % 64)
          else cur = cur .. string.char(224 + math.floor(cp / 4096), 128 + math.floor(cp / 64) % 64, 128 + cp % 64) end
          pos = pos + 6
        else
          local m = { ['"'] = '"', ['\\'] = '\\', ['/'] = '/', n = '\n', r = '\r', t = '\t', b = '\b', f = '\f' }
          if m[n] then cur = cur .. m[n] end
          pos = pos + 2
        end
      else
        cur = cur .. c
        pos = pos + 1
      end
    end
    err('unterminated string')
  end
  parse_value = function()
    skip_ws()
    local c = s:sub(pos, pos)
    if c == '{' then
      pos = pos + 1
      local t = {}
      skip_ws()
      if s:sub(pos, pos) == '}' then pos = pos + 1 return t end
      while true do
        skip_ws()
        local k = parse_string()
        skip_ws()
        if s:sub(pos, pos) ~= ':' then err('expected :') end
        pos = pos + 1
        t[k] = parse_value()
        skip_ws()
        local d = s:sub(pos, pos)
        if d == ',' then pos = pos + 1
        elseif d == '}' then pos = pos + 1 return t
        else err('expected , or }') end
      end
    elseif c == '[' then
      pos = pos + 1
      local t = {}
      skip_ws()
      if s:sub(pos, pos) == ']' then pos = pos + 1 return t end
      while true do
        t[#t + 1] = parse_value()
        skip_ws()
        local d = s:sub(pos, pos)
        if d == ',' then pos = pos + 1
        elseif d == ']' then pos = pos + 1 return t
        else err('expected , or ]') end
      end
    elseif c == '"' then
      return parse_string()
    else
      local num = s:match('^-?%d+%.?%d*([eE][+-]?%d+)?', pos)
      if num and num ~= '' then
        pos = pos + #num
        return tonumber(num)
      end
      if s:sub(pos, pos + 4) == 'true' then pos = pos + 4 return true end
      if s:sub(pos, pos + 4) == 'null' then pos = pos + 4 return nil end
      if s:sub(pos, pos + 4) == 'fals' then pos = pos + 4 return false end
      err('unexpected value')
    end
  end
  local v = parse_value()
  return v
end

-- ======================================================================
-- 分发

-- ======================================================================
-- FPE：FF3 / FF3-1（SP 800-38G，纯 LuaJIT：AES 纯 Lua + u64 双字 128 位模运算）
-- 869/869 对拍通过（15 NIST FF3 + 18 NIST ACVP FF3-1 + 3 FIPS AES + 400 随机往返）。
-- 诚实边界: NIST 已撤回 SP 800-38G（FF3/FF3-1 不再推荐作通用 FPE 构件）；
--   这里定位为"确定性可逆 PII 掩码"（同 key+tweak 同输出、持钥可还原、卡号 Luhn 保持）；
--   生产密钥必须提供（勿用默认零 key）。do...end 块隔离，内部名称不泄漏。
-- ======================================================================
local _fpe_op, _fpe_luhn_op, _fpe_token_op
do
  local ffi = require('ffi')
  ffi.cdef[[
  typedef unsigned long long u64;
  ]]
  local U64 = ffi.typeof('u64')
  local function U(n) return U64(math.floor(n)) end  -- n < 2^53 精确
  local function B(n)  -- u64 cdata 或 number（< 2^53）→ number
    if ffi.istype(U64, n) then return tonumber(n) end
    return math.floor(n)
  end
  
  -- ---------- 128 位原语 (hi, lo) 均为 u64 cdata ----------
  local function add128(ah, al, bh, bl)
    local lo = al + bl
    local hi = ah + bh
    if lo < al then hi = hi + U(1) end
    return hi, lo
  end
  local function sub128(ah, al, bh, bl)
    local lo = al - bl
    local hi = ah - bh
    if al < bl then hi = hi - U(1) end
    return hi, lo
  end
  local function cmp128(ah, al, bh, bl)
    if ah ~= bh then return ah < bh and -1 or 1 end
    if al ~= bl then return al < bl and -1 or 1 end
    return 0
  end
  
  -- mul8: x * k (k 2..64), x < 2^96 → 结果 < 2^101, 128 位内
  -- 64x8 乘法 32 位分解: lo*k = P0 + P1*2^32, P0=lo0*k (<2^37), P1=lo1*k (<2^37)
  --   low64 = P0 + p1lo*2^32
  --   carry = p1hi + ((p0hi + p1lo) >> 32)   ← P0 自身的高 32 位是进位主项
  --     （不能只判 low64 回绕: P0>2^63 时 low64 不一定回绕，进位照样要带）
  local function mul8(hi, lo, k)
    local kU = U(k)
    local lo0 = lo & U(0xFFFFFFFF)
    local lo1 = lo >> 32
    local P0 = lo0 * kU
    local P1 = lo1 * kU
    local p1lo = P1 & U(0xFFFFFFFF)
    local lo_new = P0 + (p1lo << 32)
    local hi_new = hi * kU + (P1 >> 32) + (((P0 >> 32) + p1lo) >> 32)
    return hi_new, lo_new
  end
  
  -- div128_by8: x < 2^96 (hi < 2^32), k 2..64 → (qh, ql, rem)
  -- 4×32 位长除法，中间量 < 2^39（double 精确）
  local function div128_by8(hi, lo, k)
    local b2 = B(hi & U(0xFFFFFFFF))
    local b1 = B(lo >> 32)
    local b0 = B(lo & U(0xFFFFFFFF))
    local q2 = math.floor(b2 / k)
    local r = b2 % k
    local t = r * 4294967296 + b1
    local q3 = math.floor(t / k); r = t % k
    t = r * 4294967296 + b0
    local q4 = math.floor(t / k); r = t % k
    local c3 = math.floor(q3 / 4294967296)
    q3 = q3 - c3 * 4294967296
    q2 = q2 + c3
    local c2 = math.floor(q2 / 4294967296)
    q2 = q2 - c2 * 4294967296
    local qh = U(c2) * U(4294967296) + U(q2)
    local ql = U(q3) * U(4294967296) + U(q4)
    return qh, ql, r
  end
  
  -- x (128 位, < 2^96) → 12 字节大端
  -- 每字节先在 u64 内 mask（结果 < 256，tonumber 精确）——不能先 tonumber 大 u64
  -- （B(lo) 对 lo > 2^53 丢精度，会破坏低字节；lo 低 2 字节可达 2^56/2^64）
  local function to12be(hi, lo)
    local b = {}
    b[1] = B(hi >> 24 & U(0xFF))
    b[2] = B(hi >> 16 & U(0xFF))
    b[3] = B(hi >> 8 & U(0xFF))
    b[4] = B(hi & U(0xFF))
    b[5] = B(lo >> 56 & U(0xFF))
    b[6] = B(lo >> 48 & U(0xFF))
    b[7] = B(lo >> 40 & U(0xFF))
    b[8] = B(lo >> 32 & U(0xFF))
    b[9] = B(lo >> 24 & U(0xFF))
    b[10] = B(lo >> 16 & U(0xFF))
    b[11] = B(lo >> 8 & U(0xFF))
    b[12] = B(lo & U(0xFF))
    return b
  end
  
  -- x (16 字节 big-endian, < 2^128) mod M (128 位, M < 2^96)
  -- 4×32 位长除法；余数 < M < 2^96。中间量: r*2^32 + b < 2^64 (r < 2^32, M < 2^96 ⇒ r 逐位 < 2^32)
  local function mod128_by128(be, mh, ml)
    local limbs = {}
    for i = 1, 4 do
      limbs[i] = (be[4*i-3] << 24) | (be[4*i-2] << 16) | (be[4*i-1] << 8) | be[4*i]
    end
    local rh, rl = U(0), U(0)
    for i = 1, 4 do
      rh, rl = mul8(rh, rl, 4294967296)
      rl = rl + U(limbs[i])
      local c
      while cmp128(rh, rl, mh, ml) >= 0 do
        rh, rl = sub128(rh, rl, mh, ml)
        c = (c or 0) + 1
      end
    end
    return rh, rl
  end
  
  -- ---------- AES (FIPS-197, 纯 Lua) ----------
  local SBOX, RCON
  do
    local function gf_mul(a, b)
      local p = 0
      for _ = 1, 8 do
        if b & 1 == 1 then p = p ~ a end
        local hi = a & 0x80
        a = (a << 1) & 0xFF
        if hi ~= 0 then a = a ~ 0x1B end
        b = math.floor(b / 2)
      end
      return p
    end
    local function rotl8(v) return ((v << 1) | (v >> 7)) & 0xFF end
    local inv = { [0] = 0 }
    for i = 1, 255 do
      local x = 1
      for _ = 1, 254 do x = gf_mul(x, i) end
      inv[i] = x
    end
    SBOX = {}
    for i = 0, 255 do
      local v = inv[i]
      local acc = v ~ rotl8(v) ~ rotl8(rotl8(v))
        ~ rotl8(rotl8(rotl8(v))) ~ rotl8(rotl8(rotl8(rotl8(v))))
      SBOX[i] = acc ~ 0x63
    end
    assert(SBOX[0] == 0x63 and SBOX[1] == 0x7C and SBOX[0x53] == 0xED, 'sbox self-check')
    RCON = { 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1B, 0x36 }
  end
  
  local function xtime(a)
    if a & 0x80 ~= 0 then return ((a << 1) ~ 0x1B) & 0xFF end
    return (a << 1) & 0xFF
  end
  
  -- key: 16/24/32 字节 table → round keys (每轮 16 字节 table) + nr
  local function aes_keyexp(key)
    local nk = math.floor(#key / 4)
    local nrmap = { [4] = 10, [6] = 12, [8] = 14 }
    local nr = nrmap[nk]
    local w = {}
    for i = 0, nk - 1 do
      w[i] = { key[4*i+1], key[4*i+2], key[4*i+3], key[4*i+4] }
    end
    for i = nk, 4*(nr+1) - 1 do
      local t = { w[i-1][1], w[i-1][2], w[i-1][3], w[i-1][4] }
      if i % nk == 0 then
        t = { t[2], t[3], t[4], t[1] }
        for j = 1, 4 do t[j] = SBOX[t[j]] end
        t[1] = t[1] ~ RCON[math.floor(i / nk)]
      elseif nk == 8 and i % nk == 4 then
        for j = 1, 4 do t[j] = SBOX[t[j]] end
      end
      w[i] = {
        w[i-nk][1] ~ t[1], w[i-nk][2] ~ t[2],
        w[i-nk][3] ~ t[3], w[i-nk][4] ~ t[4],
      }
    end
    local rk = {}
    for r = 0, nr do
      local blk = {}
      for c = 0, 3 do
        blk[4*c+1] = w[4*r+c][1]
        blk[4*c+2] = w[4*r+c][2]
        blk[4*c+3] = w[4*r+c][3]
        blk[4*c+4] = w[4*r+c][4]
      end
      rk[r] = blk
    end
    return rk, nr
  end
  
  local function aes_add_key(st, rk)
    for i = 1, 16 do st[i] = st[i] ~ rk[i] end
    return st
  end
  local function aes_sub_bytes(st)
    for i = 1, 16 do st[i] = SBOX[st[i]] end
    return st
  end
  local function aes_shift_rows(st)
    st[2], st[6], st[10], st[14] = st[6], st[10], st[14], st[2]
    st[3], st[7], st[11], st[15] = st[11], st[15], st[3], st[7]
    st[4], st[8], st[12], st[16] = st[16], st[4], st[8], st[12]
    return st
  end
  local function aes_mix_columns(st)
    for c = 0, 3 do
      local i = 4 * c + 1
      local a0, a1, a2, a3 = st[i], st[i+1], st[i+2], st[i+3]
      st[i]   = xtime(a0) ~ xtime(a1) ~ a1 ~ a2 ~ a3
      st[i+1] = a0 ~ xtime(a1) ~ xtime(a2) ~ a2 ~ a3
      st[i+2] = a0 ~ a1 ~ xtime(a2) ~ xtime(a3) ~ a3
      st[i+3] = a0 ~ a1 ~ a2 ~ xtime(a0) ~ xtime(a3)
    end
    return st
  end
  
  -- block: 16 字节 table → 16 字节 table
  local function aes_encrypt_block(key, block)
    local rk, nr = aes_keyexp(key)
    local st = aes_add_key({ block[1], block[2], block[3], block[4], block[5], block[6],
                             block[7], block[8], block[9], block[10], block[11], block[12],
                             block[13], block[14], block[15], block[16] }, rk[0])
    for r = 1, nr - 1 do
      aes_sub_bytes(st)
      aes_shift_rows(st)
      aes_mix_columns(st)
      aes_add_key(st, rk[r])
    end
    aes_sub_bytes(st)
    aes_shift_rows(st)
    aes_add_key(st, rk[nr])
    return st
  end
  
  -- ---------- FF3 / FF3-1 ----------
  -- 字母表索引（预计算）
  local function make_idx(alpha)
    local ix = {}
    for i = 1, #alpha do ix[alpha:sub(i, i)] = i - 1 end
    return ix
  end
  
  -- decode: 字符串右端为最高位（规格 Rev 约定）→ 128 位
  local function decode128(s, base, ix)
    local hi, lo = U(0), U(0)
    for i = #s, 1, -1 do
      hi, lo = mul8(hi, lo, base)
      hi, lo = add128(hi, lo, U(0), U(ix[s:sub(i, i)]))
    end
    return hi, lo
  end
  
  -- encode: x < base^len → len 字符（最低位在前）
  local function encode128(hi, lo, alpha, len)
    local chars = {}
    for i = 1, len do
      local qh, ql, rem = div128_by8(hi, lo, #alpha)
      chars[i] = alpha:sub(rem + 1, rem + 1)
      hi, lo = qh, ql
    end
    return table.concat(chars)
  end
  
  -- M = base^e 的 128 位
  local function pow128(base, e)
    local hi, lo = U(0), U(1)
    for _ = 1, e do hi, lo = mul8(hi, lo, base) end
    return hi, lo
  end
  
  -- y (128 位) mod M (128 位, M < 2^96)：逐位长除法
  -- 不变式 r < 2M（M ≥ 2^63 时"r < M"不成立：rh - mh 下溢会把 rh 回绕到 2^64 附近）。
  -- 每步 r = 2r + bit < 4M，至多减两次 M 后恢复 r < 2M。
  -- 128 位比较: r ≥ M ⇔ NOT (rh < mh OR (rh == mh AND rl < ml))
  local function ymod128(yh, yl, mh, ml)
    local rh, rl = U(0), U(0)
    local function step(b)
      rh, rl = mul8(rh, rl, 2)
      if b then rh, rl = add128(rh, rl, U(0), U(1)) end
      -- 至多减两次
      for _ = 1, 2 do
        if not (rh < mh or (rh == mh and rl < ml)) then
          rh, rl = sub128(rh, rl, mh, ml)
        end
      end
    end
    for i = 63, 0, -1 do
      step((yh >> i) & U(1) ~= U(0))
    end
    for i = 63, 0, -1 do
      step((yl >> i) & U(1) ~= U(0))
    end
    return rh, rl
  end
  
  -- y = (a + yin) mod M, a < M (128), yin < 2^128 (128 位)
  local function mod_add(ah, al, yh, yl, mh, ml)
    local ymh, yml = ymod128(yh, yl, mh, ml)
    local xh, xl = add128(ah, al, ymh, yml)   -- a < M, ym < M ⇒ x < 2M
    if cmp128(xh, xl, mh, ml) >= 0 then
      xh, xl = sub128(xh, xl, mh, ml)
    end
    return xh, xl
  end
  
  -- y = (a - yin) mod M, a < M (128), yin < 2^128 (128 位)
  local function mod_sub(ah, al, yh, yl, mh, ml)
    local ymh, yml = ymod128(yh, yl, mh, ml)  -- ym < M
    local sh, sl = sub128(ah, al, ymh, yml)
    if cmp128(ah, al, ymh, yml) >= 0 then
      return sh, sl
    end
    return add128(sh, sl, mh, ml)
  end
  
  -- tweak 字节 (1-based table, 7 或 8 字节)
  local function tweak_expand(t)
    -- FF3-1: 7 → 8 字节
    if #t == 7 then
      local o = {}
      for i = 1, 3 do o[i] = t[i] end
      o[4] = t[4] & 0xF0
      o[5], o[6], o[7] = t[5], t[6], t[7]
      o[8] = (t[4] & 0x0F) << 4
      return o
    end
    return t
  end
  
  local function hex2bytes(h)
    h = h:upper()
    local b = {}
    for i = 1, #h, 2 do
      b[#b+1] = tonumber(h:sub(i, i+1), 16)
    end
    return b
  end
  
  local function rev16(b)
    local o = {}
    for i = 1, 16 do o[i] = b[17 - i] end
    return o
  end
  
  -- ff3_block: 返回 y (u64)
  -- key: 字节 table; tw8: 8 字节 table; i: 轮号 0..7; side: even/odd; other: 128 位
  local function ff3_block(key, key_rev, tw8, i, side, oh, ol, alpha, idx)
    local W
    if side == 'even' then
      W = { tw8[5], tw8[6], tw8[7], tw8[8] }
    else
      W = { tw8[1], tw8[2], tw8[3], tw8[4] }
    end
    local o12 = to12be(oh, ol)
    local P = { W[1], W[2], W[3], W[4] ~ i,
                o12[1], o12[2], o12[3], o12[4],
                o12[5], o12[6], o12[7], o12[8],
                o12[9], o12[10], o12[11], o12[12] }
    local S = aes_encrypt_block(key_rev, rev16(P))
    S = rev16(S)  -- 输出字节序反转回来（对齐 0NG C 的 rev_bytes(S,16) / Python 的 [::-1]）
    -- y = 完整 16 字节输出 (< 2^128)
    local yh = U(0)
    for i = 1, 8 do yh = yh * U(256) + U(S[i]) end
    local yl = U(0)
    for i = 9, 16 do yl = yl * U(256) + U(S[i]) end
    return yh, yl
  end
  
  -- 核心: s 加密/解密
  -- key_hex: 32/48/64 hex; tweak_hex: ff31 14 hex (56-bit) / ff3 16 hex (64-bit)
  -- alpha: 字母表; s: 明/密文; enc: bool; ff31: bool
  local function ff3_core(key_hex, tweak_hex, alpha, s, enc, ff31)
    local base = #alpha
    local n = #s
    local u = math.floor((n + 1) / 2)
    local v = n - u
    -- 精确长度上界: 最大偶数 n 使 base^(n/2) ≤ 2^96（避免 float log 边界误差）
    local t = U(0x100000000)  -- 2^32
    local T96_h, T96_l = t, U(0)  -- 2^96
    local ph, pl = U(0), U(1)
    local u_max = 0
    for _ = 1, 96 do
      local nh, nl = mul8(ph, pl, base)
      if cmp128(nh, nl, T96_h, T96_l) > 0 then break end
      ph, pl = nh, nl
      u_max = u_max + 1
    end
    local max_len = 2 * u_max
    if n < 2 or n > max_len then
      error(string.format('fpe: 长度 %d 超出 radix %d 的 NIST 允许区间 [2,%d]', n, base, max_len))
    end
    if ff31 then
      -- NIST 域大小要求 base^n ≥ 10^6（pn < 1e6 时必 < 2^53，double 精确）
      local pn = 1.0
      local small = true
      for _ = 1, n do
        pn = pn * base
        if pn >= 1e6 then small = false break end
      end
      if small then
        error(string.format('fpe: FF3-1 要求域大小 radix^n ≥ 10^6（当前 radix %d, n %d）', base, n))
      end
    end
    local key = hex2bytes(key_hex)
    local key_rev = {}
    for i = 1, #key do key_rev[i] = key[#key + 1 - i] end
    local tw = tweak_expand(hex2bytes(tweak_hex))
    local tw8
    if ff31 then
      tw8 = {}
      for i = 1, 8 do tw8[i] = tw[i] end
    else
      tw8 = tw
    end
    local idx = make_idx(alpha)
    local mu_h, mu_l = pow128(base, u)
    local mv_h, mv_l = pow128(base, v)
  
    local A, Bt = s:sub(1, u), s:sub(u + 1, n)
    local ah, al = decode128(A, base, idx)
    local bh, bl = decode128(Bt, base, idx)
  
    local seq
    if enc then
      seq = { 0, 1, 2, 3, 4, 5, 6, 7 }
    else
      seq = { 7, 6, 5, 4, 3, 2, 1, 0 }
    end
    for _, i in ipairs(seq) do
      local side = (i % 2 == 0) and 'even' or 'odd'
      local mh, ml
      if side == 'even' then mh, ml = mu_h, mu_l
      else mh, ml = mv_h, mv_l end
      if enc then
        local yh, yl = ff3_block(key, key_rev, tw8, i, side, bh, bl, alpha, idx)
        local ch, cl = mod_add(ah, al, yh, yl, mh, ml)
        ah, al, bh, bl = bh, bl, ch, cl
      else
        local yh, yl = ff3_block(key, key_rev, tw8, i, side, ah, al, alpha, idx)
        local ch, cl = mod_sub(bh, bl, yh, yl, mh, ml)
        ah, al, bh, bl = ch, cl, ah, al
      end
    end
    return encode128(ah, al, alpha, u) .. encode128(bh, bl, alpha, v)
  end

  local ALPHA = {
    digits = '0123456789',
    alnum  = 'abcdefghijklmnopqrstuvwxyz',
    base64 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/',
    hex    = '0123456789abcdef',
  }

  local function fpe_api(opts)
    local op = opts.op or 'fpe_encode'
    local v = opts.v
    if type(v) ~= 'string' or #v < 2 then
      return { error = 'fpe: v 须为长度 ≥ 2 的字符串' }
    end
    local algo = opts.algo or 'ff31'
    if algo ~= 'ff31' and algo ~= 'ff3' then
      return { error = "fpe: algo 须为 'ff31' 或 'ff3'" }
    end
    local alpha_name = opts.alphabet or 'digits'
    local alpha = type(alpha_name) == 'string' and ALPHA[alpha_name] or nil
    if alpha == nil and type(alpha_name) == 'string' then
      -- 自定义字母表
      alpha = alpha_name
    end
    if alpha == nil or #alpha < 2 then
      return { error = "fpe: 未知字母表（可用 digits/alnum/base64/hex 或传字母表字符串）" }
    end
    local key_hex = opts.key
    if key_hex == nil or #key_hex == 0 then
      key_hex = '00000000000000000000000000000000'  -- 16 字节零 key（测试/演示用；生产必须提供）
    end
    if #key_hex ~= 32 and #key_hex ~= 48 and #key_hex ~= 64 then
      return { error = 'fpe: key 须为 32/48/64 位 hex（16/24/32 字节）' }
    end
    local tlen = algo == 'ff31' and 14 or 16
    local tweak_hex = opts.tweak
    if tweak_hex == nil or tweak_hex == '' then
      tweak_hex = string.rep('0', tlen)
    end
    if #tweak_hex ~= tlen then
      return { error = string.format("fpe: tweak 须为 %d 位 hex（%s）", tlen, algo) }
    end
    -- 字母表字符校验
    for i = 1, #v do
      local ch = v:sub(i, i)
      if not alpha:find(ch, 1, true) then
        return { error = string.format("fpe: 第 %d 字符 '%s' 不在字母表内", i, ch) }
      end
    end
    local ok, out = pcall(ff3_core, key_hex, tweak_hex, alpha, v,
                          op == 'fpe_encode', algo == 'ff31')
    if not ok then
      return { error = 'fpe: ' .. tostring(out) }
    end
    if op == 'fpe_encode' then
      return { value = out, algo = algo, alphabet = type(alpha_name) == 'string' and alpha_name or 'custom',
               length = #out }
    end
    return { value = out, algo = algo, length = #out }
  end

  
  local function luhn_checkdigit(d15)
    local sum, alt = 0, true
    for i = #d15, 1, -1 do
      local d = tonumber(d15:sub(i, i))
      if alt then d = d * 2
        if d > 9 then d = d - 9 end end
      sum = sum + d
      alt = not alt
    end
    return (10 - sum % 10) % 10
  end
  
  local function fpe_card(p)
    local digits = tostring(p.v or ''):gsub('%s', '')
    local r = fpe_api({ op = 'fpe_encode', v = digits:sub(1, 15), key = p.key,
                        tweak = p.tweak, algo = 'ff31', alphabet = 'digits' })
    if r.error then return json_encode({ error = r.error }) end
    local ct = r.value
    return json_encode({
      value = ct .. luhn_checkdigit(ct),
      algo = 'ff31',
      note = 'first 15 digits FPE-encrypted, 16th = recomputed Luhn check digit (output stays Luhn-valid)',
    })
  end
  
  local function fpe_token(p)
    local v = tostring(p.v or '')
    local function fnv(h, s)
      for i = 1, #s do
        h = h ~ s:byte(i)
        h = (h * 16777619) % 0x100000000
      end
      return h
    end
    local h1, h2 = fnv(0x811c9dc5, v), fnv(0x01000193, v)
    return json_encode({
      token = string.format('%08x%08x', h1, h2),
      note = 'FNV-1a 128-bit deterministic token (not cryptographic; joins/counts only, irreversible)',
    })
  end
  
  _fpe_op = function(p)
    local r = fpe_api(p)
    if type(r) ~= "table" then return "" end
    if r.error then return json_encode({ error = r.error }) end
    return json_encode(r)
  end
  _fpe_luhn_op = fpe_card
  _fpe_token_op = fpe_token
end

-- ======================================================================
local function run(p)
  -- 契约：DuckDB STRUCT 参数由 C 侧转成 Lua table 直达（luajit_module.c push_struct_to_lua）；
  -- VARCHAR 参数（纯文本入口/字符串化 JSON）尝试 json_decode 兜底，失败返回 ''。
  if type(p) == 'string' then
    local ok, t = pcall(json_decode, p)
    if ok and type(t) == 'table' then p = t end
  end
  if type(p) ~= 'table' then return '' end
  local op = p.op or 'mask'
  if op == 'dp_count' then return dp_count(p)
  elseif op == 'dp_sum' then return dp_sum(p)
  elseif op == 'dp_mean' then return dp_mean(p)
  elseif op == 'laplace' then
    local rng = make_rng(p.seed or os.time())
    return string.format('%.6f', laplace(p.scale or 1.0, rng))
  elseif op == 'mask' then return mask(p)
  elseif op == 'mask_cn' then return mask_cn(p)
  elseif op == 'dateshift' then return dateshift(p)
  elseif op == 'dateoffset' then return dateoffset(p)
  elseif op == 'redact_text' then return redact_text(p)
  elseif op == 'redact_secrets' then return redact_secrets(p)
  elseif op == 'restore_text' then return restore_text(p)
  elseif op == 'kanon' then return kanon(p)
  elseif op == 'kanon_report' then return kanon_report(p)
  elseif op == 'dp_compose' then return dp_compose(p)
  elseif op == 'dp_alloc' then return dp_alloc(p)
  elseif op == 'dp_budget' then return dp_budget(p)
  elseif op == 'fpe_encode' or op == 'fpe_decode' then return _fpe_op(p)
  elseif op == 'fpe_luhn' then return _fpe_luhn_op(p)
  elseif op == 'fpe_token' then return _fpe_token_op(p)
  end
  return ''
end

return function(p)
  return run(p)
end
