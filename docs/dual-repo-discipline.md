# 双仓零漂移纪律（dual-repo zero-drift discipline）

> 来源：djouallah/dax-sql-duckdb 深度调研（#2026120310，wiki `raw/articles/research/dax-sql-duckdb-djouallah-20261203.md`）
> 该项目用 submodule 钉 `stable` 分支 + CI 双跑（扩展内嵌编译器 vs 同 commit Node 版，同 SQL 同行才绿），
> 实现「扩展跟随编译器、永不领先」。本仓把它移植成 Lua libs 语境的等价物。

## 一句话

**lib 逻辑只活在本仓；扩展仓（duckdb-luajit）是解释器+桥，零 lib 逻辑；任何 lib 字节变更必须经过
`parity_check`（同一文件字节在独立 LuaJIT 与扩展内嵌 LuaJIT 两臂逐字节对拍）与 `release_gate`
（INDEX.v2 供应链一致性 + 语法门 + parity）两道机械验收，才能进 main（=发布）。**

## dax-sql 五条规则 → 本仓映射

| dax-sql 的规则 | 本仓现状 | 本仓机制 |
|---|---|---|
| 编译器逻辑只活一个仓（扩展零编译器逻辑） | libs 在本仓、扩展仓是 C++ 解释器+UDF 桥 ✅ | 维持边界：新 lib 不进扩展仓；扩展仓只收解释器/桥/语法能力 |
| 集成层钉 stable 分支，「跟随不领先」 | install 拉 GitHub main HEAD，无 pin | `release_gate` 是推送前的机械验收（等价于「移动 pin 前库仓 CI 绿」）；运行时缓存陈旧由 `upgrade` mode 与 `install` 校验兜底 |
| CI 双跑对拍：同 commit 两臂，同 SQL 同行 | test_*.lua（CLI）与 test_*.sql（扩展）各自存在，互不绑定 | **`scripts/parity_check.sh`**：同一 wrapper 源码、同一 lib 字节，arm A=独立 LuaJIT CLI，arm B=扩展 compile 后调用，输出哨兵提取后 `diff` 逐字节 |
| 一个 wrong answer 修在库里，带测试 | （惯例已有） | parity 抓到的差异一律修 lib 本体（见首日战果），禁止在 harness 里「归一化掉」 |
| 移 submodule 前 dax-sql CI 绿 | push = 发布，无门 | **`scripts/release_gate.sh`** 四检查（见下） |

## 本仓四个漂移向量与闭点

1. **install 缓存陈旧**（历史多次咬人：「更新 lib 后必须清缓存重 install」）→ gate 第 2 项让
   「worktree 字节 == INDEX.v2 sha256 == 已提交态」成为推送前硬约束；E2E 测试前先刷缓存。
2. **E2E 证据不绑版本**（CI 绿 ≠ 测了哪个 commit 的 lib）→ parity 输出行内嵌
   `lib sha256 + git 每路径短 SHA + 扩展 .so sha256`，每条 PASS 自带版本锚。
3. **序列化不确定**（json_encode 用 `pairs`，键序跨 LuaJIT 实例不稳定）→ 首日 parity 实锤后已修
   （privacy.lua 键排序输出）；新 lib 的 JSON 输出一律确定性序列化。
4. **push 即发布、无门** → `release_gate.sh`；两处真实遗漏已在首日被机械抓出（见首日战果）。

## 用法

```bash
# 单 lib parity（开发循环里随时跑）
bash scripts/parity_check.sh crc32

# 推送前全门（默认 parity 哨兵 = crc32 privacy；可加自己的 lib 名）
bash scripts/release_gate.sh
```

parity 探针放 `scripts/parity_probes/<lib>.lua`（`return { <args>... }`，参数为 Lua 原生值；
wrapper 生成器兼容 `return function` 与 `return table.run` 两种 lib 形态）。

## 边界（防误用）

- parity 管「**同一 lib 字节 × 两个 Lua 环境**」的行为一致；DuckDB 类型桥（struct→table 等）
  的一致性归既有 `test_*.sql`（E2E 断言）管——两层各管一段，不要合并。
- **随机 op（dp_*/laplace 等）不进 parity**——两臂本就该输出不同，进了对拍必炸；parity 只对拍确定性契约。
- harness 对 JSON 字符串输出不做归一化：内容差异是真差异；键序差异也是真差异（修 lib，不是修 harness）。

## 首日战果（2026-12-03，机制自证）

1. **parity 首跑抓真 bug**：privacy `redact_text` 两臂 7/8 逐字节一致，第 8 探针内容相同但 JSON
   键序不同（`pairs` 遍历序跨实例不稳定）→ 修 `json_encode` 键排序输出；157 CLI 断言 + 24 E2E
   断言全绿后 parity 8/8。同根问题此前在 xcheck 时代被当「测试别直接比 JSON」的 workaround
   记过，根因这次才被机械门逼出来修掉。
2. **gate 首跑抓发布流程遗漏**：vips 的 INDEX.v2 版本列停在 `uncommitted`（lib 已提交 1b2b682
   但 regen 忘了做）——即「install 完整性门对不上」的状态已在 main 上，被第 2 项检查机械抓出。
