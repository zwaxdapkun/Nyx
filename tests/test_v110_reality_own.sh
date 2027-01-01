#!/usr/bin/env bash
# v1.1.0 Reality 自有域名伪装: 解析/默认关/失败回退/启用/doctor/卸载清单
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (missing: $2)" ;; esac; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh

TD=$(mktemp -d)
cleanup() {
    [ -f "$TD/work/nyx-site.pid" ] && kill "$(cat "$TD/work/nyx-site.pid")" 2>/dev/null
    rm -rf "$TD"
}
trap cleanup EXIT
WORK_DIR="$TD/work"; CONF_DIR="$TD/conf"
mkdir -p "$WORK_DIR/cert" "$CONF_DIR"
export WORK_DIR CONF_DIR
show_progress() { :; }
open_firewall_port() { :; }
audit_log() { :; }
P_REALITY_VISION=1; P_REALITY_GRPC=0; VPS_MODE=1; KEEP_CREDS=1
REALITY_SNI="www.microsoft.com"; REALITY_FALLBACK_SNI="www.microsoft.com"

echo "[resolve_reality_own_domain]"
REALITY_DOMAIN="node.example.com"
eq "$(resolve_reality_own_domain)" "node.example.com" "env domain wins"
REALITY_DOMAIN="none"
eq "$(resolve_reality_own_domain)" "" "none means off"
nyx_setting_set "REALITY_OWN_DOMAIN" "saved.example.com"
REALITY_DOMAIN=""
eq "$(resolve_reality_own_domain)" "saved.example.com" "keep_creds reuses saved"
KEEP_CREDS=0
eq "$(resolve_reality_own_domain)" "" "no keep_creds means off"
KEEP_CREDS=1
valid_domain_name "node.example.com" && ok "valid domain" || bad "valid domain"
valid_domain_name "bad_domain" && bad "invalid domain rejected" || ok "invalid domain rejected"
valid_domain_name "-bad.example.com" && bad "leading dash rejected" || ok "leading dash rejected"

echo "[setup default off]"
REALITY_DOMAIN="none"; REALITY_SNI="www.microsoft.com"
setup_reality_own_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$REALITY_OWN_ACTIVE" "0" "off not active"
eq "$REALITY_DEST_HOST" "www.microsoft.com" "off dest is borrowed sni"
eq "$REALITY_DEST_PORT" "443" "off dest port 443"
eq "$(nyx_setting_get REALITY_OWN_ENABLED)" "0" "off persisted disabled"
eq "$(nyx_setting_get REALITY_OWN_DOMAIN)" "" "explicit none clears saved"

echo "[setup fallback dns mismatch]"
reality_own_dns_ok() { return 1; }
REALITY_DOMAIN="node.example.com"; REALITY_SNI="node.example.com"
setup_reality_own_domain "203.0.113.10" "" >"$TD/out.log" 2>&1; out=$(cat "$TD/out.log")
eq "$REALITY_OWN_ACTIVE" "0" "dns mismatch not active"
eq "$REALITY_SNI" "www.microsoft.com" "dns mismatch sni reverts"
eq "$REALITY_DEST_HOST" "www.microsoft.com" "dns mismatch dest borrowed"
has "$out" "已回退借用 SNI" "fallback reason shown"
eq "$(nyx_setting_get REALITY_OWN_DOMAIN)" "node.example.com" "fallback keeps domain for retry"

echo "[setup fallback nat / invalid / no reality]"
VPS_MODE=2; REALITY_SNI="node.example.com"
setup_reality_own_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$REALITY_OWN_ACTIVE" "0" "nat fallback"
VPS_MODE=1; REALITY_DOMAIN="bad_domain"; REALITY_SNI="bad_domain"
setup_reality_own_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$REALITY_SNI" "www.microsoft.com" "invalid domain fallback"
REALITY_DOMAIN="node.example.com"; P_REALITY_VISION=0
setup_reality_own_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$REALITY_OWN_ACTIVE" "0" "no reality fallback"
P_REALITY_VISION=1

echo "[setup success with local site]"
reality_own_dns_ok() { return 0; }
# 自签证书冒充已签发证书, cert_valid 打桩放行; 站点与健康检查走真实路径
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 90 \
    -keyout "$(reality_own_key_file)" -out "$(reality_own_cert_file)" \
    -subj "/CN=node.example.com" -addext "subjectAltName=DNS:node.example.com" >/dev/null 2>&1
reality_own_cert_valid() { return 0; }
create_systemd_service() {
    # $3 为完整命令, 测试环境直接后台运行并记录 pid
    bash -c "$3" >/dev/null 2>&1 &
    echo $! > "${WORK_DIR}/nyx-site.pid"
}
has_systemd() { return 1; }
REALITY_DOMAIN="node.example.com"; REALITY_SNI="node.example.com"
setup_reality_own_domain "203.0.113.10" "" >/dev/null 2>&1
eq "$REALITY_OWN_ACTIVE" "1" "success active"
eq "$REALITY_SNI" "node.example.com" "success sni is own domain"
eq "$REALITY_DEST_HOST" "127.0.0.1" "success dest loopback"
eq "$REALITY_DEST_PORT" "$REALITY_OWN_SITE_PORT" "success dest site port"
eq "$(nyx_setting_get REALITY_OWN_ENABLED)" "1" "success persisted enabled"
eq "$(manifest_get REALITY_OWN_DOMAIN)" "node.example.com" "manifest records domain"
grep -qi "nyx" "$WORK_DIR/site/index.html" && bad "site page has no nyx mark" || ok "site page has no nyx mark"
reality_own_site_ok "node.example.com" "$REALITY_OWN_SITE_PORT" \
    && ok "site serves tls page" || bad "site serves tls page"

echo "[doctor reality own]"
DOCTOR_PASS=0; DOCTOR_WARN=0; DOCTOR_FAIL=0
doctor_dns_probe() { echo "ok 1 5"; }
cat > "$WORK_DIR/singbox.json" <<EOF
{"inbounds":[{"type":"vless","tag":"vless-reality-in",
 "tls":{"server_name":"node.example.com",
        "reality":{"handshake":{"server":"127.0.0.1","server_port":${REALITY_OWN_SITE_PORT}}}}}]}
EOF
out=$(doctor_reality_own 2>&1)
has "$out" "自有域名伪装已启用" "doctor enabled line"
has "$out" "***.example.com" "doctor masks first label"
has "$out" "证书有效" "doctor cert ok"
has "$out" "本机静态站响应正常" "doctor site ok"
has "$out" "handshake 目标指向本机静态站" "doctor dest ok"
nyx_setting_set "REALITY_OWN_ENABLED" "0"
out=$(doctor_reality_own 2>&1)
has "$out" "未启用 (借用 SNI 模式)" "doctor off info line"

echo "[static wiring]"
grep -q 'REALITY_DOMAIN="${REALITY_DOMAIN:-}"' nyx.sh && ok "env var defined" || bad "env var defined"
grep -q '\[ -t 0 \]' nyx.sh && ok "auto ask only interactive tty" || bad "auto ask only interactive tty"
grep -q '是否启用 Reality 自有域名伪装' nyx.sh && ok "wizard prompt once" || bad "wizard prompt once"
grep -q '"handshake": {"server": reality_dest, "server_port": reality_dest_port}' nyx.sh \
    && ok "config handshake dest vars" || bad "config handshake dest vars"
grep -q 'reality_own_domain=$(manifest_get "REALITY_OWN_DOMAIN")' nyx.sh \
    && ok "uninstall reads manifest" || bad "uninstall reads manifest"
grep -q 'nyx-site' nyx.sh && ok "site unit wired" || bad "site unit wired"

echo "[site probe construction]"
probe_body=$(sed -n '/^reality_own_site_ok()/,/^}/p' nyx.sh)
case "$probe_body" in *curl*) bad "probe does not depend on curl" ;; *) ok "probe does not depend on curl" ;; esac
has "$probe_body" "server_hostname=domain" "probe sends domain SNI"
has "$probe_body" "127.0.0.1" "probe connects loopback"
has "$probe_body" "CERT_NONE" "probe loopback skips chain verify"
grep -q 'reality_own_site_ok "$domain" "$site_port" 3' nyx.sh \
    && ok "doctor reuses site probe with retry" || bad "doctor reuses site probe with retry"
reality_own_site_ok "node.example.com" "1" 1 \
    && bad "probe fails on closed port" || ok "probe fails on closed port"

# 空连接不得堵死静态站: TLS 握手须在连接线程内 (accept 主循环握手会全堵)
python3 -c "import socket,time; s=socket.create_connection(('127.0.0.1',$REALITY_OWN_SITE_PORT)); time.sleep(8)" &
idle_pid=$!
sleep 0.5
reality_own_site_ok "node.example.com" "$REALITY_OWN_SITE_PORT" 2 \
    && ok "idle conn does not block site" || bad "idle conn does not block site"
kill "$idle_pid" 2>/dev/null || true
grep -q "process_request_thread" nyx.sh \
    && ok "site handshake in conn thread" || bad "site handshake in conn thread"

echo "reality-own: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
