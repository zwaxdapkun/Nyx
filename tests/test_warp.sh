#!/usr/bin/env bash
# WARP 路由解锁测试: 开关解析 / 注册响应解析 / 配置生成金样 (关=无 endpoints, 开=字段正确)
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d); WORK_DIR=$(mktemp -d)
trap 'rm -rf "$CONF_DIR" "$WORK_DIR"' EXIT

echo "[resolve_warp_unlock matrix]"
rm -f "$CONF_DIR/settings.env"
WARP_UNLOCK="1"; eq "$(resolve_warp_unlock)" "1" "explicit 1"
WARP_UNLOCK="0"; eq "$(resolve_warp_unlock)" "0" "explicit 0"
WARP_UNLOCK="";  eq "$(resolve_warp_unlock)" "0" "default off"
nyx_setting_set "WARP_UNLOCK_ENABLED" "1"
eq "$(resolve_warp_unlock)" "1" "saved on"
WARP_UNLOCK="0"; eq "$(resolve_warp_unlock)" "0" "explicit wins over saved"
WARP_UNLOCK=""

echo "[warp_parse_reg]"
FIXTURE='{"config":{"client_id":"AQID","interface":{"addresses":{"v4":"172.16.0.2","v6":"2606:4700:110:1234::1"}},"peers":[{"public_key":"PUBKEY=","endpoint":{"host":"engage.cloudflareclient.com:2408","v4":"162.159.192.1:2408"}}]}}'
PARSED=$(echo "$FIXTURE" | warp_parse_reg) && ok "parse ok" || bad "parse ok"
echo "$PARSED" | grep -q '^WARP_PEER_PUB=PUBKEY=$' && ok "peer pub" || bad "peer pub"
echo "$PARSED" | grep -q '^WARP_ADDR_V4=172.16.0.2$' && ok "addr v4" || bad "addr v4"
echo "$PARSED" | grep -q '^WARP_RESERVED=1,2,3$' && ok "reserved bytes" || bad "reserved bytes"
echo "$PARSED" | grep -q '^WARP_ENDPOINT_HOST=engage.cloudflareclient.com$' && ok "endpoint host port stripped" || bad "endpoint host port stripped"
echo '{"config":{}}' | warp_parse_reg >/dev/null 2>&1 && bad "incomplete rejected" || ok "incomplete rejected"
echo 'not json' | warp_parse_reg >/dev/null 2>&1 && bad "garbage rejected" || ok "garbage rejected"

echo "[warp_gen_keypair openssl fallback]"
KEYS=$(warp_gen_keypair) && ok "keypair generated" || bad "keypair generated"
eq "$(echo "$KEYS" | awk '{print length($1), length($2)}')" "44 44" "base64 32B keys"

echo "[config generation golden]"
python3 - <<'PYEOF' && ok "config gen warp on/off" || bad "config gen warp on/off"
import json, os, re, subprocess, sys, tempfile
src = open("nyx.sh", encoding="utf-8").read()
blocks = re.findall(r"<<'PYEOF'\n(.*?)\nPYEOF", src, re.S)
block = next(b for b in blocks if "warp-out" in b and "warp_domains" in b)
base = {k: "0" for k in ["P_ARGO","P_REALITY_GRPC","P_ANYTLS","P_HY2","P_TUIC","P_SS","ENABLE_TFO","hy2_obfs_active"]}
base.update({
 "P_REALITY_VISION":"1","WORK_DIR":"","REALITY_SNI":"www.microsoft.com","TLS_SNI":"www.microsoft.com",
 "OUTBOUND_STRATEGY":"prefer_ipv4","p_rel_v":"20004","uuid_rel_v":"44444444-4444-4444-4444-444444444444",
 "reality_priv":"PRIV","reality_sid":"abcd","warp_domains":"netflix.com,openai.com",
 "WARP_PRIVATE_KEY":"WPRIV=","WARP_PEER_PUB":"WPUB=","WARP_ENDPOINT_HOST":"engage.cloudflareclient.com",
 "WARP_ENDPOINT_PORT":"2408","WARP_ADDR_V4":"172.16.0.2","WARP_ADDR_V6":"2606:4700:110::1","WARP_RESERVED":"1,2,3",
})
def gen(warp):
    with tempfile.TemporaryDirectory() as td:
        env = {**os.environ, **base, "WORK_DIR": td, "warp_active": warp}
        subprocess.run([sys.executable, "-c", block], env=env, check=True)
        return json.load(open(os.path.join(td, "singbox.json")))
off, on = gen("0"), gen("1")
assert "endpoints" not in off and "rules" not in off["route"] and "final" not in off["route"], "off must match legacy"
assert off["outbounds"] == on["outbounds"] and off["inbounds"] == on["inbounds"]
ep = on["endpoints"][0]
assert ep["type"] == "wireguard" and ep["tag"] == "warp-out" and ep["mtu"] == 1280
assert ep["address"] == ["172.16.0.2/32", "2606:4700:110::1/128"]
peer = ep["peers"][0]
assert peer["public_key"] == "WPUB=" and peer["port"] == 2408 and peer["reserved"] == [1,2,3]
assert peer["allowed_ips"] == ["0.0.0.0/0", "::/0"]
rule = on["route"]["rules"][0]
assert rule == {"domain_suffix": ["netflix.com", "openai.com"], "outbound": "warp-out"}
assert on["route"]["final"] == "direct"
PYEOF

echo "[static assertions]"
grep -q 'WARP_UNLOCK_ENABLED' nyx.sh && ok "setting persisted" || bad "setting persisted"
grep -q '降级为全部直连' nyx.sh && ok "degrade path present" || bad "degrade path"
grep -q 'warp.env' nyx.sh && ok "warp.env persistence" || bad "warp.env"

echo "warp: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
