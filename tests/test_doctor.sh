#!/usr/bin/env bash
# nyx doctor 只读诊断测试: 正常/服务停/端口缺失/DNS 失败/纯 IPv6/无证书无 WARP/
# Hy2 跳跃不一致/参数错误/敏感信息不输出/只读性
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (missing: $2)" ;; esac; }
hasnt() { case "$1" in *"$2"*) bad "$3 (unexpected: $2)" ;; *) ok "$3" ;; esac; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

SECRET_UUID="11111111-2222-3333-4444-555555555555"
SECRET_PASS="doctor-secret-password"
SECRET_TOKEN="doctor-secret-token"
PUBLIC_IP="203.0.113.77"
ARGO_DOMAIN_FIXTURE="secret-tunnel.trycloudflare.com"

setup_fixture() {
    rm -rf "$TMP/work" "$TMP/conf" "$TMP/units"
    mkdir -p "$TMP/work/cert" "$TMP/conf" "$TMP/units"
    WORK_DIR="$TMP/work"; CONF_DIR="$TMP/conf"; NYX_SYSTEMD_DIR="$TMP/units"
    export WORK_DIR CONF_DIR NYX_SYSTEMD_DIR
    cat > "$WORK_DIR/singbox.json" <<EOF
{
  "dns": {"servers": [{"type": "local", "tag": "local"}]},
  "inbounds": [
    {"type": "vless", "tag": "argo-vless-in", "listen": "127.0.0.1", "listen_port": 21001,
     "users": [{"uuid": "$SECRET_UUID"}]},
    {"type": "vless", "tag": "vless-reality-in", "listen": "::", "listen_port": 443,
     "users": [{"uuid": "$SECRET_UUID", "flow": "xtls-rprx-vision"}],
     "tls": {"enabled": true, "server_name": "www.microsoft.com",
             "reality": {"enabled": true, "handshake": {"server": "www.microsoft.com", "server_port": 443},
                         "private_key": "$SECRET_PASS", "short_id": ["abcd"]}}},
    {"type": "hysteria2", "tag": "hy2-in", "listen": "::", "listen_port": 22002,
     "users": [{"password": "$SECRET_PASS"}],
     "obfs": {"type": "salamander", "password": "$SECRET_PASS"},
     "tls": {"enabled": true, "alpn": ["h3"]}}
  ],
  "outbounds": [{"type": "direct", "tag": "direct",
                 "domain_resolver": {"server": "local", "strategy": "prefer_ipv4"}}],
  "endpoints": [{"type": "wireguard", "tag": "warp-out", "private_key": "$SECRET_PASS"}],
  "route": {"default_domain_resolver": "local"}
}
EOF
    printf '#!/bin/sh\nexit 0\n' > "$WORK_DIR/sing-box"
    chmod +x "$WORK_DIR/sing-box"
    echo "SUB_TOKEN=$SECRET_TOKEN" > "$CONF_DIR/creds.env"
    echo "SUB_PORT=23003" > "$CONF_DIR/ports.env"
    printf '443/tcp\n22002/udp\n23003/tcp\n80/tcp\n' > "$CONF_DIR/opened_ports.list"
    echo "24000:24080:22002" > "$CONF_DIR/hy2_hop.conf"
    echo "warp-fixture" > "$CONF_DIR/warp.env"
    cat > "$CONF_DIR/settings.env" <<'EOF'
ADDR_FAMILY=双栈 (IPv4 + IPv6)
HY2_OBFS_ENABLED=1
WARP_UNLOCK_ENABLED=1
SUB_HTTPS_ENABLED=0
EOF
    for u in nyx-singbox nyx-argo-router nyx-cloudflared nyx-hy2-hop; do
        echo "[Service]" > "$NYX_SYSTEMD_DIR/$u.service"
    done
    echo "argo $ARGO_DOMAIN_FIXTURE $PUBLIC_IP" > "$WORK_DIR/info.txt"
    printf 'nameserver 127.0.0.53\nnameserver 198.51.100.53\n' > "$TMP/resolv.conf"
    NYX_RESOLV_CONF="$TMP/resolv.conf"; export NYX_RESOLV_CONF
    printf 'MemTotal: 2097152 kB\nMemAvailable: 1048576 kB\n' > "$TMP/meminfo"
    NYX_MEMINFO_FILE="$TMP/meminfo"; export NYX_MEMINFO_FILE
    echo "0.10 0.20 0.30 1/100 123" > "$TMP/loadavg"
    NYX_LOADAVG_FILE="$TMP/loadavg"; export NYX_LOADAVG_FILE
    printf 'reno cubic bbr\n' > "$TMP/avail-cc"; NYX_TCP_AVAIL_CC_FILE="$TMP/avail-cc"; export NYX_TCP_AVAIL_CC_FILE
    echo "bbr" > "$TMP/cc"; NYX_TCP_CC_FILE="$TMP/cc"; export NYX_TCP_CC_FILE
    cat > "$TMP/snapshot" <<'EOF'
Netid State Recv-Q Send-Q Local Address:Port Peer Address:Port
tcp LISTEN 0 4096 *:443 *:*
udp UNCONN 0 0 *:22002 *:*
EOF
    DOCTOR_TEST_SNAPSHOT="$TMP/snapshot"
    DOCTOR_TEST_INACTIVE_UNIT=""
    DOCTOR_TEST_DNS_MODE="ok"
    DOCTOR_TEST_SNI_MODE="ok"
}

# 测试替身: 只替换外部状态读取, 不改变 doctor 判定逻辑
doctor_has_systemd() { return 0; }
doctor_unit_state() {
    if [ "$1" = "${DOCTOR_TEST_INACTIVE_UNIT:-}" ]; then echo "inactive"; else echo "active"; fi
}
doctor_listen_snapshot() { cat "$DOCTOR_TEST_SNAPSHOT"; }
doctor_dns_probe() {
    case "${DOCTOR_TEST_DNS_MODE:-ok}" in
        all-fail) echo "fail 0 5" ;;
        v6-only)
            if [ "$2" = "AAAA" ]; then echo "ok 1 5"; else echo "fail 0 5"; fi ;;
        *)
            case "$1" in
                *nonexistent*) echo "fail 0 5" ;;
                *) echo "ok 2 5" ;;
            esac ;;
    esac
}
doctor_sni_probe() {
    if [ "${DOCTOR_TEST_SNI_MODE:-ok}" = "ok" ]; then
        echo "ok TLS=TLSv1.3 ALPN=h2 耗时=10ms"
    else
        echo "warn 连接或证书校验未通过 (TimeoutError)"
    fi
}
doctor_unit_memory_mb() { echo 12; }

echo "[doctor normal]"
setup_fixture
out=$(cmd_doctor); rc=$?
eq "$rc" "0" "normal exit 0"
has "$out" "sing-box check 通过" "config check pass"
has "$out" "服务 nyx-singbox 运行中" "service pass"
has "$out" "已部署协议端口均在本机监听" "listen pass"
has "$out" "Hy2 端口跳跃区间有效" "hy2 hop pass"
has "$out" "Argo 隧道已配置" "argo configured"
has "$out" "WARP 解锁已开启" "warp on"
has "$out" "IP 证书加密订阅未启用" "no cert info, not fail"
has "$out" "systemd-resolved stub" "resolv stub detected"
has "$out" "NXDOMAIN 行为未见异常" "nxdomain pass"
has "$out" "BBR 已生效" "bbr pass"
has "$out" "汇总:" "summary printed"
hasnt "$out" "$SECRET_UUID" "uuid not printed"
hasnt "$out" "$SECRET_PASS" "password not printed"
hasnt "$out" "$SECRET_TOKEN" "token not printed"
hasnt "$out" "$PUBLIC_IP" "public ip not printed"
hasnt "$out" "$ARGO_DOMAIN_FIXTURE" "argo domain not printed"
hasnt "$out" "198.51.100.53" "nameserver address masked"

echo "[doctor service down + port missing]"
setup_fixture
DOCTOR_TEST_INACTIVE_UNIT="nyx-singbox"
grep -v '22002' "$TMP/snapshot" > "$TMP/snapshot2"; DOCTOR_TEST_SNAPSHOT="$TMP/snapshot2"
out=$(cmd_doctor); rc=$?
eq "$rc" "1" "service down exit 1"
has "$out" "服务 nyx-singbox 状态为 inactive" "inactive reported"
has "$out" "22002/udp" "missing listen port reported"

echo "[doctor dns all fail]"
setup_fixture
DOCTOR_TEST_DNS_MODE="all-fail"
out=$(cmd_doctor); rc=$?
eq "$rc" "1" "dns all fail exit 1"
has "$out" "系统 DNS 全部解析失败" "dns failure reported with next step"

echo "[doctor pure ipv6]"
setup_fixture
sed -i 's/^ADDR_FAMILY=.*/ADDR_FAMILY=纯 IPv6 (无公网 IPv4)/' "$CONF_DIR/settings.env"
DOCTOR_TEST_DNS_MODE="v6-only"
out=$(cmd_doctor); rc=$?
eq "$rc" "0" "pure ipv6 exit 0 (A failure is warning)"
has "$out" "纯 IPv6" "pure ipv6 family shown"
has "$out" "DNS AAAA example.com" "aaaa probe shown"

echo "[doctor no warp / no cert]"
setup_fixture
sed -i 's/^WARP_UNLOCK_ENABLED=.*/WARP_UNLOCK_ENABLED=0/' "$CONF_DIR/settings.env"
out=$(cmd_doctor); rc=$?
eq "$rc" "0" "no warp/cert exit 0"
has "$out" "WARP 解锁未启用" "warp off info"
has "$out" "IP 证书加密订阅未启用" "cert off info"

echo "[doctor hy2 hop mismatch]"
setup_fixture
echo "24000:24080:22999" > "$CONF_DIR/hy2_hop.conf"
out=$(cmd_doctor); rc=$?
eq "$rc" "1" "hy2 hop mismatch exit 1"
has "$out" "Hy2 端口跳跃配置不一致" "hop mismatch reported"

echo "[doctor cert enabled but missing]"
setup_fixture
sed -i 's/^SUB_HTTPS_ENABLED=.*/SUB_HTTPS_ENABLED=1/' "$CONF_DIR/settings.env"
out=$(cmd_doctor); rc=$?
eq "$rc" "1" "cert missing exit 1"
has "$out" "IP 证书缺失" "cert missing reported"

echo "[doctor --sni]"
setup_fixture
out=$(cmd_doctor --sni); rc=$?
eq "$rc" "0" "--sni ok exit 0"
has "$out" "Reality SNI TLS 复检通过" "--sni pass reported"
setup_fixture
DOCTOR_TEST_SNI_MODE="warn"
out=$(cmd_doctor --sni); rc=$?
eq "$rc" "0" "--sni warn still exit 0"
has "$out" "TLS 复检未完全通过" "--sni warn reported"

echo "[doctor bad args]"
out=$(cmd_doctor --dns-compare 2>&1); rc=$?
eq "$rc" "2" "unknown arg exit 2"
has "$out" "用法: nyx doctor" "usage printed"
if grep -q -- '--dns-compare' nyx.sh; then bad "no dns-compare in nyx.sh"; else ok "no dns-compare in nyx.sh"; fi

echo "[doctor read-only static audit]"
doctor_body=$(sed -n '/^# nyx doctor: 只读诊断/,/^cmd_sub_on()/p' nyx.sh)
for forbidden in 'systemctl restart' 'systemctl start' 'systemctl stop' 'systemctl enable' \
                 'systemctl disable' 'iptables' 'ip6tables' 'ufw ' 'write_sni_scanner' \
                 'install_deps' 'curl ' 'wget ' 'mkdir ' 'rm -' 'mv -' 'cp -' 'tee '; do
    hasnt "$doctor_body" "$forbidden" "doctor body has no: $forbidden"
done
route_line=$(grep -n 'doctor 为只读命令' nyx.sh | head -1 | cut -d: -f1)
install_line=$(grep -n '^install_self_cli$' nyx.sh | head -1 | cut -d: -f1)
[ -n "$route_line" ] && [ -n "$install_line" ] && [ "$route_line" -lt "$install_line" ] \
    && ok "doctor routed before install_self_cli" || bad "doctor routed before install_self_cli"
grep -q '15) cmd_doctor' nyx.sh && ok "menu entry 15 wired" || bad "menu entry 15 wired"
grep -q 'doctor \[--sni\]' nyx.sh && ok "usage lists doctor" || bad "usage lists doctor"

echo "doctor assertions: pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
