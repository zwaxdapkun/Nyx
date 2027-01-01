#!/usr/bin/env bash
# v1.1.0 第四批方便小项: SUB_PORT / doctor 建议 / 校验步骤 / 客户端提示 / 发布节奏
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d); WORK_DIR=$(mktemp -d)
trap 'rm -rf "$CONF_DIR" "$WORK_DIR"' EXIT

echo "[resolve_sub_port]"
USED_PORTS_IN_RUN=" 443 20000"
VPS_MODE="1"; NAT_SUB_PORT=""
SUB_PORT_INPUT="8443"; eq "$(resolve_sub_port)" "8443" "指定端口生效"
grep -q "^SUB_PORT=8443" "$CONF_DIR/ports.env" && ok "指定端口持久化" || bad "指定端口持久化"
SUB_PORT_INPUT="443"
if resolve_sub_port >/dev/null 2>"$WORK_DIR/err"; then bad "与 Reality 443 冲突应报错"; else ok "与 Reality 443 冲突报错"; fi
grep -q "冲突" "$WORK_DIR/err" && ok "冲突原因明示" || bad "冲突原因明示"
SUB_PORT_INPUT="abc"
resolve_sub_port >/dev/null 2>&1 && bad "非法端口应报错" || ok "非法端口报错"
SUB_PORT_INPUT="70000"
resolve_sub_port >/dev/null 2>&1 && bad "超范围端口应报错" || ok "超范围端口报错"
# 双设不一致报错; NAT 同义
VPS_MODE="2"; SUB_PORT_INPUT="8443"; NAT_SUB_PORT="9443"
resolve_sub_port >/dev/null 2>&1 && bad "双设不一致应报错" || ok "双设不一致报错"
SUB_PORT_INPUT=""; NAT_SUB_PORT="9443"; USED_PORTS_IN_RUN=" 443"
eq "$(resolve_sub_port)" "9443" "NAT 仅 NAT_SUB_PORT 生效"
# 非 NAT 单独 NAT_SUB_PORT 不生效, 走沿用已保存 (ports.env 现为 9443)
VPS_MODE="1"; NAT_SUB_PORT="12345"; SUB_PORT_INPUT=""; KEEP_CREDS="1"
eq "$(resolve_sub_port)" "9443" "非 NAT 忽略 NAT_SUB_PORT 沿用已保存"
# 未设沿用已保存 (重装持久化)
NAT_SUB_PORT=""; eq "$(resolve_sub_port)" "9443" "未设沿用已保存端口"

echo "[doctor 建议文案补齐]"
if grep -E 'doctor_report (warn|fail)' nyx.sh | grep -v "下一步" | grep -q .; then
    bad "doctor warn/fail 均含下一步"
else
    ok "doctor warn/fail 均含下一步"
fi

echo "[文案小项]"
grep -q "主机名落点超时" nyx.sh && ok "timeoutms 表述已修" || bad "timeoutms 表述已修"
grep -q "timeoutms" nyx.sh && bad "无 timeoutms 残留" || ok "无 timeoutms 残留"
grep -q "客户端提示 (有限测试)" nyx.sh && ok "面板/info 客户端提示" || bad "面板/info 客户端提示"
grep -q "sha256sum -c SHA256SUMS" README.md && ok "README 校验步骤显眼化" || bad "README 校验步骤显眼化"
grep -q "SUB_PORT" README.md && ok "README 环境变量表含 SUB_PORT" || bad "README 环境变量表含 SUB_PORT"
grep -q "发布节奏" README.md && grep -q "发布节奏" CHANGELOG.md \
    && ok "发布节奏声明 README+CHANGELOG" || bad "发布节奏声明 README+CHANGELOG"

echo "convenience: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
