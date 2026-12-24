#!/usr/bin/env bash
# IP 证书加密订阅测试: 开关解析 / scheme 降级 / 订阅服务 HTTPS 冒烟 / 静态断言
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d); WORK_DIR=$(mktemp -d); WEB_ROOT=$(mktemp -d)
trap 'rm -rf "$CONF_DIR" "$WORK_DIR" "$WEB_ROOT"' EXIT
mkdir -p "${WORK_DIR}/cert"

echo "[resolve_sub_https matrix]"
rm -f "$CONF_DIR/settings.env"
SUB_HTTPS="1"; eq "$(resolve_sub_https)" "1" "explicit 1"
SUB_HTTPS="0"; eq "$(resolve_sub_https)" "0" "explicit 0"
SUB_HTTPS="";  eq "$(resolve_sub_https)" "0" "default off"
nyx_setting_set "SUB_HTTPS_ENABLED" "1"
eq "$(resolve_sub_https)" "1" "saved on"
SUB_HTTPS="0"; eq "$(resolve_sub_https)" "0" "explicit wins over saved"
SUB_HTTPS=""

echo "[sub_scheme degrade]"
eq "$(sub_scheme)" "http" "no cert -> http degrade"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 \
    -keyout "$(sub_ip_key_file)" -out "$(sub_ip_cert_file)" \
    -subj "/CN=203.0.113.10" -addext "subjectAltName=IP:203.0.113.10" >/dev/null 2>&1
sub_ip_cert_valid && ok "fixture cert valid" || bad "fixture cert valid"
eq "$(sub_scheme)" "https" "valid cert + saved on -> https"
SUB_HTTPS="0"; eq "$(sub_scheme)" "http" "switch off -> http"
SUB_HTTPS=""

echo "[sub server https smoke]"
mkdir -p "${WEB_ROOT}/tok123"
echo "nodes-content" > "${WEB_ROOT}/tok123/sub.txt"
write_sub_server_script
python3 "${WORK_DIR}/sub_server.py" --port 18443 --root "$WEB_ROOT" --token tok123 \
    --timeout 5 --cert "$(sub_ip_cert_file)" --key "$(sub_ip_key_file)" &
SRV=$!
sleep 1
BODY=$(curl -sk --max-time 3 https://127.0.0.1:18443/tok123/sub.txt || true)
eq "$BODY" "nodes-content" "https serves whitelist path"
CODE=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 https://127.0.0.1:18443/tok123/evil.txt || true)
eq "$CODE" "404" "https still whitelist-only"
kill $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true

echo "[static assertions]"
grep -q -- '--cert-profile shortlived' nyx.sh && ok "shortlived profile" || bad "shortlived profile"
grep -q 'IP_CERT_IP' nyx.sh && ok "manifest ip cert" || bad "manifest ip cert"
grep -q '订阅降级明文 HTTP' nyx.sh && ok "degrade warning" || bad "degrade warning"
grep -q 'ensure_acme' nyx.sh && ok "shared acme install" || bad "shared acme"

echo "ipcert: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
