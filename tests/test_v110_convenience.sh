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


echo "[validate_sub_port_early 部署前校验]"
# 存量机场景: 已保存 Reality 443 + SUB 8443, AUTO_MODE 计划 PREFER_443
printf 'REALITY_VISION=443\nARGO_ENTRY=12001\nSUB_PORT=8443\n' > "$CONF_DIR/ports.env"
VPS_MODE="1"; NAT_SUB_PORT=""; KEEP_CREDS="1"
P_REALITY_VISION=1; P_ANYTLS=0; P_REALITY_GRPC=0; P_ARGO=1
P_HY2=0; P_TUIC=0; P_SS=0; P_SNELL=0; P_MIERU=0; P_SUDOKU=0
PREFER_443="1"; SUB_PORT_INPUT="443"
validate_sub_port_early >/dev/null 2>"$WORK_DIR/err" && bad "存量机 SUB_PORT=443+PREFER_443 应部署前报错" || ok "存量机 SUB_PORT=443+PREFER_443 部署前报错"
grep -q "冲突" "$WORK_DIR/err" && ok "部署前冲突原因明示" || bad "部署前冲突原因明示"
# 与已保存协议端口冲突 (alloc 子 shell 不回传 USED 的漏检场景)
SUB_PORT_INPUT="12001"
validate_sub_port_early >/dev/null 2>&1 && bad "与已保存 Argo 端口冲突应报错" || ok "与已保存 Argo 端口冲突报错"
# 合法指定与未指定通过
SUB_PORT_INPUT="8443"; validate_sub_port_early >/dev/null 2>&1 && ok "合法指定端口通过" || bad "合法指定端口通过"
SUB_PORT_INPUT=""; validate_sub_port_early >/dev/null 2>&1 && ok "未指定通过" || bad "未指定通过"
SUB_PORT_INPUT="abc"; validate_sub_port_early >/dev/null 2>&1 && bad "非法端口部署前报错" || ok "非法端口部署前报错"
# 校验位置: deploy_all 中须在 stop_all_services 之前
vline=$(grep -n "validate_sub_port_early" nyx.sh | tail -n 1 | cut -d: -f1)
sline=$(grep -n "stop_all_services" nyx.sh | tail -n 1 | cut -d: -f1)
[ "$vline" -lt "$sline" ] && ok "校验在停旧服务之前" || bad "校验在停旧服务之前 (v=$vline s=$sline)"

# 校验顺序: AUTO 路径 SUB_PORT 校验须在自有域名提问之前
wline=$(grep -n "validate_sub_port_early" nyx.sh | sed -n '2p' | cut -d: -f1)
pline=$(grep -n "是否启用自有域名伪装" nyx.sh | head -n 1 | cut -d: -f1)
[ -n "$wline" ] && [ "$wline" -lt "$pline" ] && ok "SUB_PORT 校验在自有域名提问之前" || bad "SUB_PORT 校验在自有域名提问之前 (w=$wline p=$pline)"
grep -q "interactive_wizard || return 1" nyx.sh && ok "向导校验失败中止部署" || bad "向导校验失败中止部署"

echo "convenience: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
