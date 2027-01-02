#!/usr/bin/env bash
# v1.2.0 NaiveProxy: 选择开关/端口/域名优先级/证书三情形/配置订阅/生命周期
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (missing: $2)" ;; esac; }
hasnt() { case "$1" in *"$2"*) bad "$3 (unexpected: $2)" ;; *) ok "$3" ;; esac; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh

TD=$(mktemp -d)
trap 'rm -rf "$TD"' EXIT
WORK_DIR="$TD/work"; CONF_DIR="$TD/conf"
mkdir -p "$WORK_DIR/cert" "$CONF_DIR"
export WORK_DIR CONF_DIR
show_progress() { :; }
open_firewall_port() { :; }
audit_log() { :; }
VPS_MODE=1; KEEP_CREDS=1; NAT_SUB_PORT=""; SUB_PORT_INPUT=""

echo "[protocol selection]"
NAIVE=""; apply_protocol_selection "11" && eq "$P_NAIVE" "1" "编号 11 选 Naive" || bad "编号 11 选 Naive"
NAIVE="1"; apply_protocol_selection "A"
eq "$((P_REALITY_VISION + P_ARGO + P_NAIVE))" "3" "NAIVE=1 叠加方案 A"
NAIVE="1"; apply_protocol_selection "C"
eq "$P_NAIVE" "1" "NAIVE=1 叠加方案 C"
NAIVE="0"
if apply_protocol_selection "11"; then bad "NAIVE=0 压过编号 11"; else ok "NAIVE=0 压过编号 11"; fi
eq "$P_NAIVE" "0" "NAIVE=0 后标志关闭"
NAIVE=""; apply_protocol_selection "B"
eq "$P_NAIVE" "0" "方案 B 不含 Naive (默认关)"

echo "[naive port]"
NAIVE=""; apply_protocol_selection "1 11"
printf 'REALITY_VISION=443\nARGO_ENTRY=12001\nSUB_PORT=8443\nREALITY_OWN_SITE=18001\n' > "$CONF_DIR/ports.env"
P_ARGO=1; PREFER_443="1"
NAIVE_PORT_INPUT="443"; validate_naive_port_early >/dev/null 2>&1 && bad "拒 443" || ok "拒 443 (方案 B)"
NAIVE_PORT_INPUT="80"; validate_naive_port_early >/dev/null 2>&1 && bad "拒 80" || ok "拒 80 (保续期)"
NAIVE_PORT_INPUT="1023"; validate_naive_port_early >/dev/null 2>&1 && bad "拒低位端口" || ok "拒低位端口"
NAIVE_PORT_INPUT="8443"; validate_naive_port_early >/dev/null 2>&1 && bad "与已保存 SUB_PORT 冲突报错" || ok "与已保存 SUB_PORT 冲突报错"
SUB_PORT_INPUT="9443"; NAIVE_PORT_INPUT="9443"
validate_ports_early >/dev/null 2>&1 && bad "与显式 SUB_PORT 早期冲突报错" || ok "与显式 SUB_PORT 早期冲突报错"
SUB_PORT_INPUT=""; NAIVE_PORT_INPUT="12001"
validate_naive_port_early >/dev/null 2>&1 && bad "与已保存 Argo 端口冲突报错" || ok "与已保存 Argo 端口冲突报错"
NAIVE_PORT_INPUT="23456"; validate_naive_port_early >/dev/null 2>&1 && ok "合法显式端口通过" || bad "合法显式端口通过"
USED_PORTS_IN_RUN=" 443"
eq "$(resolve_naive_port)" "23456" "显式端口解析生效"
grep -q "^NAIVE=23456" "$CONF_DIR/ports.env" && ok "显式端口落盘 ports.env" || bad "显式端口落盘 ports.env"
# SUB_PORT 与已保存 NAIVE / REALITY_OWN_SITE 冲突 (零冲突三处必改之一)
SUB_PORT_INPUT="23456"; validate_sub_port_early >/dev/null 2>&1 && bad "SUB_PORT 与已保存 NAIVE 冲突报错" || ok "SUB_PORT 与已保存 NAIVE 冲突报错"
SUB_PORT_INPUT="18001"; validate_sub_port_early >/dev/null 2>&1 && bad "SUB_PORT 与已保存静态站端口冲突报错" || ok "SUB_PORT 与已保存静态站端口冲突报错"
SUB_PORT_INPUT=""
# 随机分配避让存量端口
printf 'REALITY_VISION=443\nSUB_PORT=8443\n' > "$CONF_DIR/ports.env"
NAIVE_PORT_INPUT=""; USED_PORTS_IN_RUN=" 443"
p=$(resolve_naive_port)
if [ "$p" -ge 15000 ] && [ "$p" -le 58000 ] && [ "$p" != "8443" ]; then ok "随机高位端口避让存量 ($p)"; else bad "随机高位端口避让存量 (got=$p)"; fi
# 已保存 443 不沿用
printf 'NAIVE=443\nSUB_PORT=8443\n' > "$CONF_DIR/ports.env"
p=$(resolve_naive_port)
[ "$p" != "443" ] && [ "$p" -ge 15000 ] && ok "已保存 443 不沿用重新随机" || bad "已保存 443 不沿用 (got=$p)"
grep -q 'USED_PORTS_IN_RUN=" ${p_argo_entry}.*${p_naive}' nyx.sh && ok "USED 重建含 p_naive" || bad "USED 重建含 p_naive"
if grep 'PREFER_443' nyx.sh | grep -q 'P_NAIVE'; then bad "443 链不含 Naive"; else ok "443 链不含 Naive"; fi
argo_line=$(grep -n 'p_argo_entry=$(alloc_port' nyx.sh | cut -d: -f1)
naive_line=$(grep -n 'p_naive=$(resolve_naive_port)' nyx.sh | cut -d: -f1)
vision_line=$(grep -n 'p_rel_v=$(alloc_port' nyx.sh | head -n 1 | cut -d: -f1)
[ "$argo_line" -lt "$naive_line" ] && [ "$naive_line" -lt "$vision_line" ] \
    && ok "分配顺序 Argo 后 Vision 前" || bad "分配顺序 Argo 后 Vision 前"

echo "[domain priority]"
NAIVE_DOMAIN="naive.example.com"; REALITY_DOMAIN="reality.example.com"
nyx_setting_set "NAIVE_DOMAIN" "saved-naive.example.com"
nyx_setting_set "REALITY_OWN_DOMAIN" "saved-reality.example.com"
eq "$(resolve_naive_domain)" "naive.example.com" "显式 NAIVE_DOMAIN 优先"
NAIVE_DOMAIN=""
eq "$(resolve_naive_domain)" "saved-naive.example.com" "已保存 Naive 先于显式 Reality"
nyx_setting_set "NAIVE_DOMAIN" ""
eq "$(resolve_naive_domain)" "reality.example.com" "沿用显式 REALITY_DOMAIN"
REALITY_DOMAIN=""
eq "$(resolve_naive_domain)" "saved-reality.example.com" "沿用已保存 Reality 域名"
KEEP_CREDS=0; eq "$(resolve_naive_domain)" "" "不保留凭证则无域名"
KEEP_CREDS=1; NAIVE_DOMAIN="none"
eq "$(resolve_naive_domain)" "" "none 明确不用"
NAIVE_DOMAIN=""

echo "[unique protocol hard error]"
NAIVE=""; apply_protocol_selection "11"
nyx_setting_set "NAIVE_DOMAIN" ""; nyx_setting_set "REALITY_OWN_DOMAIN" ""
REALITY_DOMAIN=""; NAIVE_DOMAIN=""
validate_naive_only_early >/dev/null 2>"$TD/err" && bad "唯一协议无域名硬报错" || ok "唯一协议无域名硬报错"
has "$(cat "$TD/err")" "NAIVE_DOMAIN" "硬报错含下一步"
NAIVE_DOMAIN="node.example.com"
validate_naive_only_early >/dev/null 2>&1 && ok "唯一协议有域名通过" || bad "唯一协议有域名通过"
VPS_MODE=2; validate_naive_only_early >/dev/null 2>&1 && bad "唯一协议 NAT 硬报错" || ok "唯一协议 NAT 硬报错"
VPS_MODE=1; apply_protocol_selection "1 11"; NAIVE_DOMAIN=""
validate_naive_only_early >/dev/null 2>&1 && ok "多协议无域名不硬报错 (只跳过)" || bad "多协议无域名不硬报错"

echo "[setup skip paths]"
DNS_OK=1; CERT_VALID=1; ISSUE_RC=0; REFRESH_RC=0
reality_own_dns_ok() { [ "$DNS_OK" = "1" ]; }
naive_dns_actual() { echo "198.51.100.9"; }
reality_own_cert_valid() { [ "$CERT_VALID" = "1" ]; }
refresh_own_domain_cert_install() { echo "$1|$2|$4" > "$TD/refresh.log"; return "$REFRESH_RC"; }
issue_own_domain_cert() { echo "$1|$2|$4" > "$TD/issue.log"; return "$ISSUE_RC"; }
P_NAIVE=1; P_REALITY_VISION=1; P_REALITY_GRPC=0
REALITY_OWN_ACTIVE=0; REALITY_OWN_FALLBACK_REASON=""; ACME_DOMAIN=""; TLS_IS_OFFICIAL=0
NAIVE_DOMAIN=""; REALITY_DOMAIN=""
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "无域名跳过" || ok "无域名跳过"
has "$(cat "$TD/out")" "未提供自有域名" "无域名跳过明示"
eq "$NAIVE_ACTIVE" "0" "无域名不生效"
VPS_MODE=2; NAIVE_DOMAIN="node.example.com"
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "NAT 跳过" || ok "NAT 跳过"
has "$(cat "$TD/out")" "NAT 模式" "NAT 跳过明示"
VPS_MODE=1; DNS_OK=0
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "DNS 不符跳过" || ok "DNS 不符跳过"
has "$(cat "$TD/out")" "198.51.100.9" "DNS 不符报实际解析结果"
DNS_OK=1
# 与 Reality 同域名同因失败合并明示
REALITY_DOMAIN="node.example.com"; REALITY_OWN_FALLBACK_REASON="证书签发失败, 请检查解析与 80 端口可达性"
CERT_VALID=0
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "同域名同因跳过" || ok "同域名同因跳过"
has "$(cat "$TD/out")" "同因未生效" "同因合并明示"
REALITY_OWN_FALLBACK_REASON=""

echo "[cert three cases]"
# 情形一: 与 Reality 同域名共用 reality_own.crt, 续期双重启
CERT_VALID=1; REALITY_OWN_ACTIVE=1
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && ok "共用 Reality 域名生效" || bad "共用 Reality 域名生效"
eq "$NAIVE_CERT_PATH" "$(reality_own_cert_file)" "共用 reality_own.crt"
has "$(cat "$TD/refresh.log")" "nyx-singbox" "共用续期重启 sing-box"
has "$(cat "$TD/refresh.log")" "nyx-site" "共用续期重启静态站"
eq "$(nyx_setting_get NAIVE_ENABLED)" "1" "生效持久化 NAIVE_ENABLED"
eq "$(manifest_get NAIVE_DOMAIN)" "node.example.com" "manifest 记录 Naive 域名"
# 情形二: 独立域名自有 naive.crt
REALITY_DOMAIN="other.example.com"; REALITY_OWN_ACTIVE=1; NAIVE_DOMAIN="naive.example.com"
setup_naive_domain "203.0.113.10" "" >/dev/null 2>&1 && ok "独立域名生效" || bad "独立域名生效"
eq "$NAIVE_CERT_PATH" "$(naive_cert_file)" "独立域名用 naive.crt"
has "$(cat "$TD/refresh.log")" "nyx-singbox" "独立续期重启 sing-box"
hasnt "$(cat "$TD/refresh.log")" "nyx-site" "独立续期不重启静态站"
# 独立域名签发失败 (80 被占) 跳过明示
CERT_VALID=0; ISSUE_RC=2
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "80 被占跳过" || ok "80 被占跳过"
has "$(cat "$TD/out")" "80 端口被占用" "80 被占明示下一步"
ISSUE_RC=0; CERT_VALID=1
# 情形三: 与 ACME 域名相同
REALITY_DOMAIN=""; NAIVE_DOMAIN="acme.example.com"; ACME_DOMAIN="acme.example.com"
TLS_IS_OFFICIAL=1
setup_naive_domain "203.0.113.10" "" >/dev/null 2>&1 && ok "ACME 正式证书生效" || bad "ACME 正式证书生效"
eq "$NAIVE_CERT_PATH" "$WORK_DIR/cert/tls.crt" "ACME 同域名指向 tls.crt"
TLS_IS_OFFICIAL=0
setup_naive_domain "203.0.113.10" "" >"$TD/out" 2>&1 && bad "ACME 自签回退跳过" || ok "ACME 自签回退跳过"
has "$(cat "$TD/out")" "自签证书" "ACME 自签跳过明示不另签"
ACME_DOMAIN=""

echo "[reality=acme renewal sharing]"
# 真实证书文件 + 真实 cert_valid 逻辑需在打桩前验证; 此处用打桩 valid 与
# refresh 捕获验证 issue_tls_certificate 的共用分支与符号链接
REALITY_DOMAIN="node.example.com"; REALITY_OWN_ACTIVE=1; CERT_VALID=1
issue_tls_certificate "acme" "node.example.com" "www.microsoft.com"
eq "$TLS_IS_OFFICIAL" "1" "同域名 TLS 正式证书"
[ -L "$WORK_DIR/cert/tls.crt" ] && ok "tls.crt 符号链接共用证书" || bad "tls.crt 符号链接共用证书"
eq "$(readlink "$WORK_DIR/cert/tls.crt")" "$(reality_own_cert_file)" "链接指向 reality_own.crt"
has "$(cat "$TD/refresh.log")" "nyx-site" "同域名续期双重启含静态站"
REALITY_OWN_ACTIVE=0

echo "[lifecycle]"
P_NAIVE=0
nyx_setting_set "NAIVE_ENABLED" "1"
setup_naive_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$(nyx_setting_get NAIVE_ENABLED)" "0" "未选重装写关闭键"
eq "$(nyx_setting_get NAIVE_DOMAIN)" "acme.example.com" "未选重装保留域名"
rm -f "$CONF_DIR/settings.env"
setup_naive_domain "203.0.113.10" "" >/dev/null 2>&1
grep -q "NAIVE_ENABLED" "$CONF_DIR/settings.env" 2>/dev/null \
    && bad "从未启用不新增 settings 键" || ok "从未启用不新增 settings 键"
grep -q 'naive_domain=$(manifest_get "NAIVE_DOMAIN")' nyx.sh \
    && ok "卸载读 manifest 清理独立域名" || bad "卸载读 manifest 清理独立域名"
grep -q 'load_or_gen_cred "PASS_NAIVE"' nyx.sh && ok "凭证生成接线" || bad "凭证生成接线"
grep -A2 'NAIVE_ACTIVE.*= "1"' nyx.sh | grep -q 'NAIVE_USER' \
    && ok "凭证门控在生效时生成" || bad "凭证门控在生效时生成"
grep 'need_cert=1' nyx.sh | grep -q 'P_NAIVE' && bad "need_cert 不含 Naive" || ok "need_cert 不含 Naive"
grep 'need_singbox=1' nyx.sh | grep -q 'P_NAIVE' && ok "need_singbox 含 Naive" || bad "need_singbox 含 Naive"

echo "[doctor]"
DOCTOR_PASS=0; DOCTOR_WARN=0; DOCTOR_FAIL=0
out=$(doctor_naive 2>&1)
eq "$out" "" "doctor 未启用静默"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 90 \
    -keyout "$(naive_key_file)" -out "$(naive_cert_file)" \
    -subj "/CN=naive.example.com" -addext "subjectAltName=DNS:naive.example.com" >/dev/null 2>&1
nyx_setting_set "NAIVE_ENABLED" "1"
nyx_setting_set "NAIVE_DOMAIN" "naive.example.com"
nyx_setting_set "NAIVE_CERT_PATH" "$(naive_cert_file)"
doctor_dns_probe() { echo "ok 1 5"; }
printf '{"inbounds":[{"type":"naive","tag": "naive-in"}]}\n' > "$WORK_DIR/singbox.json"
out=$(doctor_naive 2>&1)
has "$out" "NaiveProxy 已启用" "doctor 启用行"
has "$out" "***.example.com" "doctor 遮蔽首段"
has "$out" "证书有效" "doctor 证书有效"
has "$out" "入站已写入" "doctor 入站存在"
printf '{"inbounds":[]}\n' > "$WORK_DIR/singbox.json"
out=$(doctor_naive 2>&1)
has "$out" "无 naive 入站" "doctor 入站缺失警告含下一步"

echo "[save-ip preserves naive inbound]"
cat > "$WORK_DIR/singbox.json" <<'EOF'
{"inbounds":[{"type":"naive","tag":"naive-in","listen_port":23456}],
 "outbounds":[{"type":"direct","tag":"direct"}],
 "route":{"final":"warp-out","rules":[{"port":53,"action":"hijack-dns"}]}}
EOF
save_ip_apply_config off >/dev/null 2>&1
grep -q '"naive-in"' "$WORK_DIR/singbox.json" && ok "save-ip off 后入站仍在" || bad "save-ip off 后入站仍在"
hot_body=$(sed -n '/^hot_swap_reality_sni()/,/^}/p' nyx.sh)
hasnt "$hot_body" "naive-in" "热换 SNI 不动 Naive 入站"

echo "[config and subscription generation]"
mkdir -p "$TD/gen"
export WORK_DIR="$TD/gen" node_tag="Nyx" ENABLE_TFO="0" ENABLE_ECH="0" VPS_MODE="1"
export direct_host="203.0.113.10" direct_yaml_host="203.0.113.10" server_ip="203.0.113.10" server_ipv6="" argo_domain=""
export REALITY_SNI="www.microsoft.com" TLS_SNI="www.microsoft.com" TLS_IS_OFFICIAL="0" OUTBOUND_STRATEGY="prefer_ipv4"
export P_ARGO="0" P_REALITY_VISION="1" P_REALITY_GRPC="0" P_ANYTLS="0" P_HY2="0" P_TUIC="0" P_SS="1" P_SNELL="0" P_MIERU="0" P_SUDOKU="0"
export p_argo_vl="20001" p_argo_vm="20002" p_argo_tr="20003" p_rel_v="443" p_rel_g="20005" p_anytls="20006" p_hy2="20007" p_tuic="20008" p_ss="20009" p_snell="20010" p_mieru="20011" p_sudoku="20012" p_naive="23456"
export uuid_argo_vl="11111111-1111-1111-1111-111111111111" uuid_argo_vm="22222222-2222-2222-2222-222222222222" uuid_argo_tr="33333333333333333333333333333333"
export uuid_rel_v="44444444-4444-4444-4444-444444444444" uuid_rel_g="55555555-5555-5555-5555-555555555555" uuid_tuic="66666666-6666-6666-6666-666666666666"
export urlpath_vl="vl-aaaaa" urlpath_vm="vm-bbbbb" urlpath_tr="tr-ccccc" grpc_service="gr-ddddd"
export reality_priv="privkey" reality_sid="abcd1234" reality_pub="pubkey" REALITY_DEST_HOST="www.microsoft.com" REALITY_DEST_PORT="443"
export pass_anytls="anytlspass" pass_hy2="hy2pass" pass_tuic="tuicpass" pass_ss="sspass" pass_snell="snellpass" pass_mieru="mierupass" pass_sudoku="sudokupass"
export ss_method="aes-128-gcm" anytls_padding_json="[]" mieru_user="mu_test" snell_ok="0" mieru_ok="0" sudoku_ok="0"
export hy2_hop_active="0" hy2_hop_start="" hy2_hop_end="" hy2_obfs_active="0" pass_hy2_obfs=""
export warp_active="0" warp_global="0" warp_domains="" warp_direct_domains=""
export WARP_PRIVATE_KEY="" WARP_PEER_PUB="" WARP_ENDPOINT_HOST="" WARP_ENDPOINT_PORT="" WARP_ADDR_V4="" WARP_ADDR_V6="" WARP_RESERVED=""
export naive_user="nv_ab12" pass_naive="naivepass" NAIVE_RESOLVED_DOMAIN="naive.example.com"
export NAIVE_CERT_PATH="$TD/gen/cert/naive.crt" NAIVE_KEY_PATH="$TD/gen/cert/naive.key"
gen_run() {
    python3 - <<'PYEOF'
import os, re, subprocess, sys
src = open("nyx.sh", encoding="utf-8").read()
blocks = re.findall(r"<<'PYEOF'\n(.*?)\nPYEOF", src, re.S)
for marker in ("hy2_inbound", "obfs_q"):
    code = next(b for b in blocks if marker in b)
    r = subprocess.run([sys.executable, "-c", code], env=os.environ,
                       capture_output=True, text=True)
    if r.returncode:
        print(r.stderr[-800:], file=sys.stderr)
        sys.exit(1)
PYEOF
}
NAIVE_ACTIVE="1"; export NAIVE_ACTIVE
gen_run && ok "生成器运行 (Naive 开)" || bad "生成器运行 (Naive 开)"
python3 - "$TD/gen/singbox.json" <<'PYEOF' && ok "入站 TCP-only/users/TLS 字段" || bad "入站 TCP-only/users/TLS 字段"
import json, sys
cfg = json.load(open(sys.argv[1]))
ib = next(i for i in cfg["inbounds"] if i["type"] == "naive")
assert ib["tag"] == "naive-in" and ib["network"] == "tcp" and ib["listen_port"] == 23456
assert ib["users"] == [{"username": "nv_ab12", "password": "naivepass"}]
assert ib["tls"]["enabled"] is True and ib["tls"]["server_name"] == "naive.example.com"
assert ib["tls"]["certificate_path"].endswith("/cert/naive.crt")
# Naive 追加在 SS 之后
tags = [i["tag"] for i in cfg["inbounds"]]
assert tags.index("naive-in") > tags.index("ss-in")
PYEOF
clash=$(cat "$TD/gen/clash.yaml"); legacy=$(cat "$TD/gen/clash-legacy.yaml")
clash_naive=$(cat "$TD/gen/clash-naive.yaml" 2>/dev/null || echo MISSING)
cp "$TD/gen/clash.yaml" "$TD/clash-naive-on.yaml"
nodes=$(cat "$TD/gen/nodes.txt"); surge=$(cat "$TD/gen/surge.conf")
hasnt "$clash" "naive" "主订阅 clash.yaml 不含 naive (旧内核零破坏)"
has "$clash_naive" "type: naive" "独立订阅 clash-naive.yaml 含 naive"
has "$clash_naive" "protocol: https" "clash-naive protocol https 显式"
has "$clash_naive" "udp-over-tcp-version: 2" "clash-naive UoT v2"
has "$clash_naive" "sni: naive.example.com" "clash-naive sni 域名"
has "$clash_naive" "skip-cert-verify: false" "clash-naive 不跳过证书校验"
has "$clash_naive" "Reality-Vision" "clash-naive 含全部节点"
hasnt "$clash_naive" "ech-opts" "clash-naive 无 ech-opts"
hasnt "$legacy" "naive" "legacy 剔除 naive"
has "$nodes" "naive+https://nv_ab12:naivepass@naive.example.com:23456/?padding=true#Nyx-Naive" "nodes.txt naive 链接"
has "$nodes" "http2://bnZfYWIxMjpuYWl2ZXBhc3NAbmFpdmUuZXhhbXBsZS5jb206MjM0NTY=?padding=1&uot=2&peer=naive.example.com#Nyx-Naive" "nodes.txt Shadowrocket http2 链接"
hasnt "$surge" "naive" "surge 不写 naive"
NAIVE_ACTIVE="0"; export NAIVE_ACTIVE
gen_run && ok "生成器运行 (Naive 关)" || bad "生成器运行 (Naive 关)"
hasnt "$(cat "$TD/gen/singbox.json")" "naive" "默认关配置无 naive"
hasnt "$(cat "$TD/gen/clash.yaml")" "naive" "默认关 clash 无 naive"
cmp -s "$TD/clash-naive-on.yaml" "$TD/gen/clash.yaml" && ok "主订阅 Naive 开/关逐字节一致" || bad "主订阅 Naive 开/关逐字节一致"
[ ! -f "$TD/gen/clash-naive.yaml" ] && ok "默认关不生成 clash-naive.yaml" || bad "默认关不生成 clash-naive.yaml"
hasnt "$(cat "$TD/gen/nodes.txt")" "naive" "默认关 nodes 无 naive"

echo "[wording and pins]"
grep -q 'PIN_SINGBOX_VER="1.14.13"' nyx.sh && ok "sing-box 锁定 1.14.13" || bad "sing-box 锁定 1.14.13"
grep -q "Mihomo 内核 >=v1.19.36" nyx.sh && ok "文案 Mihomo 内核下限" || bad "文案 Mihomo 内核下限"
grep -q "Surge 不支持" nyx.sh && ok "文案 Surge 不支持" || bad "文案 Surge 不支持"
grep -q "Shadowrocket >=2.2.79" nyx.sh && ok "文案 Shadowrocket 下限" || bad "文案 Shadowrocket 下限"
grep -q "FlClash 官方版未提" nyx.sh && ok "文案 FlClash 未提支持" || bad "文案 FlClash 未提支持"
grep -q "整份校验失败" nyx.sh && ok "文案 Verge 整份失败明示" || bad "文案 Verge 整份失败明示"
grep -q "clash-naive.yaml" nyx.sh && ok "文案 独立订阅明示" || bad "文案 独立订阅明示"
grep -q "是否同时用于 Reality 自有域名伪装" nyx.sh && ok "向导共用提问" || bad "向导共用提问"
grep -Fq '11.${NC} NaiveProxy' nyx.sh && ok "向导清单 11 号" || bad "向导清单 11 号"

echo "naive: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
