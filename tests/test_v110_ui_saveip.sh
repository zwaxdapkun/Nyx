#!/usr/bin/env bash
# v1.1.0 界面优化 + nyx save-ip 出口救援测试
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

echo "[term_width / panel helpers]"
eq "$(COLUMNS=120 term_width)" "100" "width capped 100"
eq "$(COLUMNS=60 term_width)" "60" "narrow width kept"
eq "$(COLUMNS=20 term_width)" "40" "width floor 40"
# 窄终端底边不超宽: 去掉 ANSI 后字符数 <= 60
width=$(COLUMNS=60 panel_bottom 72 | python3 -c "import re,sys; print(len(re.sub(r'\x1b\[[0-9;]*m','',sys.stdin.read()).strip()))")
[ "$width" -le 60 ] && ok "panel_bottom narrow not overflow" || bad "panel_bottom narrow not overflow ($width)"
panel_row "x" | python3 -c "import re,sys; sys.exit(0 if '│  x' in re.sub(r'\x1b\[[0-9;]*m','',sys.stdin.read()) else 1)" \
    && ok "panel_row format" || bad "panel_row format"
status_icon on | grep -q "●" && ok "icon on" || bad "icon on"
status_icon off | grep -q "○" && ok "icon off" || bad "icon off"
status_icon warn | grep -q "▲" && ok "icon warn" || bad "icon warn"

echo "[resolve_save_ip matrix]"
rm -f "$CONF_DIR/settings.env"
SAVE_IP="1"; eq "$(resolve_save_ip)" "1" "explicit 1"
SAVE_IP="0"; eq "$(resolve_save_ip)" "0" "explicit 0"
SAVE_IP="";  eq "$(resolve_save_ip)" "0" "default off"
nyx_setting_set "SAVE_IP_ENABLED" "1"
eq "$(resolve_save_ip)" "1" "saved on (reinstall keeps)"
SAVE_IP="0"; eq "$(resolve_save_ip)" "0" "explicit wins over saved"
SAVE_IP=""; nyx_setting_set "SAVE_IP_ENABLED" "0"

echo "[trace parse]"
eq "$(printf 'ip=1.2.3.4\nloc=CN\nwarp=off\n' | save_ip_parse_trace)" "CN off 1.2.3.4" "parse CN"
eq "$(printf 'loc=US\nwarp=on\nip=5.6.7.8\n' | save_ip_parse_trace)" "US on 5.6.7.8" "parse US warp on"
eq "$(printf 'garbage\n' | save_ip_parse_trace)" "" "garbage empty"

echo "[save_ip_apply_config on/off + restore]"
export WARP_PRIVATE_KEY="WPRIV=" WARP_PEER_PUB="WPUB=" WARP_ENDPOINT_HOST="engage.cloudflareclient.com"
export WARP_ENDPOINT_PORT="2408" WARP_ADDR_V4="172.16.0.2" WARP_ADDR_V6="" WARP_RESERVED="1,2,3"
nyx_setting_set "WARP_BASE_DOMAINS" "netflix.com,openai.com"
nyx_setting_set "WARP_EXTRA_DOMAINS" "example.org"
nyx_setting_set "WARP_DIRECT_DOMAINS" "direct.example.com"
cat > "$WORK_DIR/singbox.json" <<'EOF'
{"log": {"level": "error"}, "inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}], "route": {"default_domain_resolver": "local"}}
EOF
cp "$WORK_DIR/singbox.json" "$WORK_DIR/orig.json"
nyx_setting_set "SAVE_IP_PREV_WARP" "0"
save_ip_apply_config on && ok "apply on (no prior warp)" || bad "apply on (no prior warp)"
python3 - "$WORK_DIR/singbox.json" <<'PYEOF' && ok "on: final warp-out + endpoint + direct-first rules" || bad "on config fields"
import json, sys
cfg = json.load(open(sys.argv[1]))
assert cfg["route"]["final"] == "warp-out"
assert any(e["tag"] == "warp-out" for e in cfg["endpoints"])
rules = cfg["route"]["rules"]
assert rules[0]["outbound"] == "direct" and rules[0]["domain_suffix"] == ["direct.example.com"]
assert rules[1]["outbound"] == "warp-out" and "example.org" in rules[1]["domain_suffix"]
PYEOF
save_ip_apply_config off && ok "apply off restores" || bad "apply off restores"
python3 - "$WORK_DIR/singbox.json" "$WORK_DIR/orig.json" <<'PYEOF' && ok "off: back to original form (no endpoints/rules/final)" || bad "off restore form"
import json, sys
cfg, orig = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
assert cfg == orig, (cfg, orig)
PYEOF
# 原状态有 WARP 分流: off 后保留端点与规则, final=direct
python3 - "$WORK_DIR/singbox.json" <<'PYEOF'
import json, sys
cfg = {"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}],
       "endpoints": [{"type": "wireguard", "tag": "warp-out"}],
       "route": {"rules": [{"domain_suffix": ["netflix.com"], "outbound": "warp-out"}], "final": "direct"}}
json.dump(cfg, open(sys.argv[1], "w"), indent=2)
PYEOF
nyx_setting_set "SAVE_IP_PREV_WARP" "1"
save_ip_apply_config on && save_ip_apply_config off && ok "apply on/off with prior warp" || bad "apply on/off with prior warp"
python3 - "$WORK_DIR/singbox.json" <<'PYEOF' && ok "off keeps warp split, final direct" || bad "off keeps warp split"
import json, sys
cfg = json.load(open(sys.argv[1]))
assert cfg["route"]["final"] == "direct"
assert any(e["tag"] == "warp-out" for e in cfg["endpoints"])
assert cfg["route"]["rules"][0]["domain_suffix"] == ["netflix.com"]
PYEOF
# 失败不改原文件: 无私钥且无端点时 on 应失败
cat > "$WORK_DIR/singbox.json" <<'EOF'
{"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}], "route": {}}
EOF
cp "$WORK_DIR/singbox.json" "$WORK_DIR/orig2.json"
( WARP_PRIVATE_KEY="" save_ip_apply_config on ) 2>/dev/null && bad "on without key rejected" || ok "on without key rejected"
cmp -s "$WORK_DIR/singbox.json" "$WORK_DIR/orig2.json" && ok "failed apply leaves file untouched" || bad "failed apply leaves file untouched"

echo "[cmd_save_ip guards]"
rm -f "$WORK_DIR/singbox.json"
cmd_save_ip >/dev/null 2>&1 && bad "no config rejected" || ok "no config rejected"
echo '{"inbounds":[],"outbounds":[],"route":{}}' > "$WORK_DIR/singbox.json"
nyx_setting_set "SAVE_IP_ENABLED" "0"
cmd_save_ip --off >/dev/null 2>&1 && ok "off when disabled is no-op ok" || bad "off when disabled is no-op ok"
cmd_save_ip --bogus >/dev/null 2>&1; [ $? -eq 2 ] && ok "bad arg exit 2" || bad "bad arg exit 2"
nyx_setting_set "SAVE_IP_ENABLED" "1"
cmd_save_ip 2>/dev/null | grep -q "已启用" && ok "already enabled reported" || bad "already enabled reported"
nyx_setting_set "SAVE_IP_ENABLED" "0"

echo "[wording: accurate definition, no exaggeration]"
grep -q "出口 IP 定位异常（被判为中国大陆）时，一键切换 WARP 全局出站" nyx.sh \
    && ok "accurate definition present" || bad "accurate definition present"
grep -q "只改出站, 不解决入站被墙" nyx.sh && ok "inbound boundary stated" || bad "inbound boundary stated"
if grep -qE "救回 ?IP|防封" nyx.sh; then bad "no exaggerated wording"; else ok "no exaggerated wording"; fi

echo "[menu/usage wiring]"
grep -q "save-ip)     shift; cmd_save_ip" nyx.sh && ok "CLI route" || bad "CLI route"
grep -q "16) *$" nyx.sh && ok "menu item 16" || bad "menu item 16"
grep -q "save-ip \[--off\]" nyx.sh && ok "usage line" || bad "usage line"

echo "ui_saveip: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
