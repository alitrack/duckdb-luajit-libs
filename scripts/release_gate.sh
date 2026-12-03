#!/bin/bash
# release_gate.sh — duckdb-luajit-libs 推送前零漂移门（借自 djouallah/dax-sql-duckdb 纪律：
# 「扩展跟随、永不领先」「one answer for one query」「移 pin 前库仓 CI 必绿」的本仓对应物）
# 检查项：
#   1. INDEX ↔ INDEX.v2 前两列逐行一致（同 lib 集合、同路径）
#   2. INDEX.v2 第 3 列 sha256 == 文件字节哈希；第 4 列 version == git 每路径 HEAD 短 SHA
#      （即：lib 必须已 commit 且 INDEX.v2 在 lib 最新一次变更后 regen 过——提交纪律的机械验收）
#   3. 每个 lib 可被 LuaJIT 编译加载（loadfile 语法门）
#   4. parity 双臂对拍（scripts/parity_check.sh，默认哨兵 crc32 privacy，可传参增减）
# 用法: bash scripts/release_gate.sh [parity_lib ...]
# 退出码: 全过 = 0
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
LUAJIT=${LUAJIT_CLI:-/mnt/d/wsl2/luajit/third_party/LuaJIT/src/luajit}
cd "$REPO" || exit 9
fail=0

echo "== 1/4 INDEX ↔ INDEX.v2 一致性 =="
n_bad=0
paste -d'|' <(cut -d'|' -f1,2 INDEX) <(cut -d'|' -f1,2 INDEX.v2) | \
  awk -F'|' '$1 != $3 || $2 != $4 {print "MISMATCH: " $0; n++} END {if (n > 0) exit 1}' || n_bad=1
[ $n_bad -eq 1 ] && { echo "FAIL: INDEX 与 INDEX.v2 集合/路径不一致"; fail=1; } || echo "OK: 68 条目两列一致"

echo "== 2/4 INDEX.v2 sha256 + 版本列（字节 vs 提交态） =="
n_sha_bad=0; n_ver_bad=0; n=0
while IFS='|' read -r name path sha ver; do
  n=$((n + 1))
  [ -f "$path" ] || { echo "MISSING FILE: $path"; n_sha_bad=$((n_sha_bad + 1)); continue; }
  actual=$(sha256sum "$path" | cut -d' ' -f1)
  [ "$actual" = "$sha" ] || { echo "SHA DRIFT: $name ($path)"; n_sha_bad=$((n_sha_bad + 1)); }
  gitsha=$(git log -1 --format=%h -- "$path")
  [ "$gitsha" = "$ver" ] || { echo "VERSION STALE: $name col4=$ver but git=$gitsha"; n_ver_bad=$((n_ver_bad + 1)); }
done < INDEX.v2
echo "audited $n entries: sha_drift=$n_sha_bad version_stale=$n_ver_bad"
[ $n_sha_bad -gt 0 ] || [ $n_ver_bad -gt 0 ] && fail=1

echo "== 3/4 全 lib 语法可加载 =="
n_syn_bad=0
while IFS='|' read -r name path _; do
  "$LUAJIT" -e "assert(loadfile('$path'))" 2>/dev/null || { echo "SYNTAX FAIL: $name ($path)"; n_syn_bad=$((n_syn_bad + 1)); }
done < INDEX
echo "syntax checked: failures=$n_syn_bad"
[ $n_syn_bad -gt 0 ] && fail=1

echo "== 4/4 parity 双臂对拍 =="
if bash "$REPO/scripts/parity_check.sh" "$@"; then :; else fail=1; fi

echo "== release_gate: $([ $fail -eq 0 ] && echo PASS || echo FAIL) =="
exit $fail
