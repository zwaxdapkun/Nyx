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
assert rules[0] == {"port": 53, "action": "hijack-dns"}, rules
assert rules[1]["outbound"] == "direct" and rules[1]["domain_suffix"] == ["direct.example.com"]
assert rules[2]["outbound"] == "warp-out" and "example.org" in rules[2]["domain_suffix"]
assert cfg["route"]["default_domain_resolver"] == {"server": "local", "strategy": "prefer_ipv4"}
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

echo "[unexported WARP vars + failure reason visible]"
# 实机路径: ensure_warp_account source warp.env 后变量未 export, apply 必须显式传参
cat > "$WORK_DIR/singbox.json" <<'EOF'
{"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}], "route": {}}
EOF
( export -n WARP_PRIVATE_KEY WARP_PEER_PUB WARP_ADDR_V4 WARP_ADDR_V6 WARP_RESERVED WARP_ENDPOINT_HOST WARP_ENDPOINT_PORT
  save_ip_apply_config on ) && ok "apply on with unexported WARP vars" || bad "apply on with unexported WARP vars"
grep -q '"final": "warp-out"' "$WORK_DIR/singbox.json" && ok "unexported apply wrote final" || bad "unexported apply wrote final"
cat > "$WORK_DIR/singbox.json" <<'EOF'
{"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}], "route": {}}
EOF
SAVE_IP_LAST_ERROR=""
( WARP_PRIVATE_KEY="" save_ip_apply_config on; echo "rc=$? err=$SAVE_IP_LAST_ERROR" > "$WORK_DIR/err.txt" ) 2>/dev/null
grep -q "rc=1" "$WORK_DIR/err.txt" && ok "missing key rc=1" || bad "missing key rc=1"
grep -q "WARP 账户信息不完整" "$WORK_DIR/err.txt" && ok "failure reason recorded" || bad "failure reason recorded"
grep -q "启用失败 (\${fail_reason})" nyx.sh && ok "enable failure prints reason" || bad "enable failure prints reason"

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
grep -q "10) *$" nyx.sh && ok "menu item 10 save-ip" || bad "menu item 10 save-ip"
grep -q "16) *$" nyx.sh && ok "menu item 16 uninstall" || bad "menu item 16 uninstall"
grep -qF '10.${NC} 出口救援' nyx.sh && ok "menu label 10 save-ip" || bad "menu label 10 save-ip"
grep -qF '16.${NC} 彻底卸载' nyx.sh && ok "menu label 16 uninstall" || bad "menu label 16 uninstall"
grep -qF '11.${NC} 更新核心' nyx.sh && ok "menu label 11 update core" || bad "menu label 11 update core"
grep -qF '12.${NC} 检查版本' nyx.sh && ok "menu label 12 self-update" || bad "menu label 12 self-update"
if grep -qE "16\..{0,4}出口救援|12\..{0,4}彻底卸载" nyx.sh; then bad "no stale menu numbers"; else ok "no stale menu numbers"; fi
grep -q "save-ip \[--off\]" nyx.sh && ok "usage line" || bad "usage line"

echo "[probe via main instance: inbound inject/remove, failure reason]"
# 探针不得另起临时 sing-box 实例 (与主服务同 WARP 身份抢占端点)
if grep -q 'sing-box" run -c' nyx.sh; then bad "no second sing-box instance for probe"; else ok "no second sing-box instance for probe"; fi
probe_port=$(save_ip_free_port)
case "$probe_port" in (*[!0-9]*|"") bad "free port numeric";; (*) ok "free port numeric";; esac
cp "$WORK_DIR/orig.json" "$WORK_DIR/singbox.json"
nyx_setting_set "SAVE_IP_PREV_WARP" "0"
save_ip_apply_config on "$probe_port" && ok "apply on with probe port" || bad "apply on with probe port"
python3 - "$WORK_DIR/singbox.json" "$probe_port" <<'PYEOF' && ok "probe inbound loopback + rule first" || bad "probe inbound fields"
import json, sys
cfg = json.load(open(sys.argv[1])); port = int(sys.argv[2])
ib = [i for i in cfg["inbounds"] if i.get("tag") == "nyx-saveip-probe"]
assert len(ib) == 1 and ib[0]["type"] == "socks"
assert ib[0]["listen"] == "127.0.0.1" and ib[0]["listen_port"] == port
assert cfg["route"]["rules"][0] == {"inbound": ["nyx-saveip-probe"], "outbound": "warp-out"}
assert cfg["route"]["final"] == "warp-out"
PYEOF
save_ip_remove_probe && ok "remove probe" || bad "remove probe"
python3 - "$WORK_DIR/singbox.json" <<'PYEOF' && ok "probe inbound+rule gone, warp kept" || bad "probe removal fields"
import json, sys
cfg = json.load(open(sys.argv[1]))
assert not [i for i in cfg.get("inbounds", []) if i.get("tag") == "nyx-saveip-probe"]
assert not [r for r in cfg["route"].get("rules", []) if "nyx-saveip-probe" in (r.get("inbound") or [])]
assert cfg["route"]["final"] == "warp-out"
assert any(e["tag"] == "warp-out" for e in cfg["endpoints"])
PYEOF
# 探针失败须经 stderr 明示原因 (命令替换子 shell 中全局变量传不回)
probe_err=$(save_ip_probe_warp "$probe_port" 2>&1 >/dev/null) && bad "probe closed port fails" || ok "probe closed port fails"
case "$probe_err" in (*trace*失败*) ok "probe failure reason on stderr";; (*) bad "probe failure reason on stderr ($probe_err)";; esac

echo "ui_saveip: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]

# 出口验证失败必须自动回滚, 不留未经验证的全局出站
grep -q "WARP 出口验证失败" nyx.sh && ok "probe fail auto-rollback message" || bad "probe fail auto-rollback message"
grep -q "验证失败即回滚" nyx.sh && ok "probe fail rollback logic" || bad "probe fail rollback logic"
# 客户端等价验证: trace 之外还要验非 CF 域名/IP 目标/大响应/UDP DNS
grep -q "客户端等价验证失败" nyx.sh && ok "client-equivalent probe checks" || bad "client-equivalent probe checks"
grep -q "save_ip_probe_udp_dns" nyx.sh && ok "udp dns probe present" || bad "udp dns probe present"
grep -q "hijack-dns" nyx.sh && ok "dns hijack rule present" || bad "dns hijack rule present"

echo "[save-ip verify targets: status code is not failure]"
grep -q "save_ip_probe_download" nyx.sh && ok "download multi-target helper" || bad "download multi-target helper"
grep -q "proof.ovh.net" nyx.sh && ok "download range fallback target" || bad "download range fallback target"
grep -q "example.net" nyx.sh && ok "domain fallback target" || bad "domain fallback target"
grep -q "1.0.0.1/cdn-cgi/trace" nyx.sh && ok "ip fallback target" || bad "ip fallback target"
grep -q '"8.8.8.8"' nyx.sh && ok "udp dns fallback target" || bad "udp dns fallback target"
# 403 响应证明通路通, 不得判失败; 全部连接失败才失败 (curl 打桩)
verify_err=$(mktemp)
curl() { echo "403 100"; return 0; }
save_ip_probe_download 1080 "$verify_err" && ok "download 403 response passes" || bad "download 403 response passes"
save_ip_http_any 1080 "$verify_err" "https://example.com/" && ok "domain 403 response passes" || bad "domain 403 response passes"
curl() { echo "206 262144"; return 0; }
save_ip_probe_download 1080 "$verify_err" && ok "download range full passes" || bad "download range full passes"
curl() { echo "curl: (7) Failed to connect" >&2; return 7; }
save_ip_probe_download 1080 "$verify_err" && bad "download all connect fail" || ok "download all connect fail"
save_ip_http_any 1080 "$verify_err" "https://example.com/" "https://example.net/" && bad "domain all connect fail" || ok "domain all connect fail"
unset -f curl
rm -f "$verify_err"

echo "[warp endpoint pick: latency]"
ping() { case "$*" in *162.159.192.1*) echo "rtt min/avg/max/mdev = 9/10/11/1 ms";; *162.159.193.1*) echo "rtt min/avg/max/mdev = 29/30/31/1 ms";; *162.159.195.1*) echo "rtt min/avg/max/mdev = 49/50/51/1 ms";; *) echo "rtt min/avg/max/mdev = 199/200/201/1 ms";; esac; }
eq "$(warp_pick_endpoint engage.cloudflareclient.com)" "162.159.192.1 10 200" "pick fastest when clearly better"
ping() { echo "rtt min/avg/max/mdev = 99/100/101/1 ms"; }
warp_pick_endpoint engage.cloudflareclient.com >/dev/null && bad "no pick when not clearly better" || ok "no pick when not clearly better"
ping() { case "$*" in *162.159.193.1*) echo "rtt min/avg/max/mdev = 9/10/11/1 ms";; *) return 1;; esac; }
eq "$(warp_pick_endpoint engage.cloudflareclient.com)" "162.159.193.1 10 timeout" "pick when hostname ping fails"
unset -f ping
# apply on with picked endpoint IP + domain_resolver; off restores prev address
cat > "$WORK_DIR/singbox.json" <<'EOF2'
{"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}],
 "endpoints": [{"type": "wireguard", "tag": "warp-out", "peers": [{"address": "engage.cloudflareclient.com", "port": 2408}]}],
 "route": {"rules": [{"domain_suffix": ["netflix.com"], "outbound": "warp-out"}], "final": "direct"}}
EOF2
nyx_setting_set "SAVE_IP_PREV_WARP" "1"
nyx_setting_set "SAVE_IP_PREV_ENDPOINT" "engage.cloudflareclient.com"
SAVE_IP_ENDPOINT_IP="162.159.192.1" save_ip_apply_config on && ok "apply on picked endpoint" || bad "apply on picked endpoint"
python3 - "$WORK_DIR/singbox.json" <<'PYEOF' && ok "picked ip + prefer_ipv4 resolver" || bad "picked ip + resolver"
import json, sys
cfg = json.load(open(sys.argv[1]))
ep = next(e for e in cfg["endpoints"] if e["tag"] == "warp-out")
assert ep["peers"][0]["address"] == "162.159.192.1"
assert ep["domain_resolver"] == {"server": "local", "strategy": "prefer_ipv4"}
PYEOF
SAVE_IP_ENDPOINT_IP="" save_ip_apply_config off && ok "apply off after pick" || bad "apply off after pick"
python3 - "$WORK_DIR/singbox.json" <<'PYEOF' && ok "off restores prev endpoint address" || bad "off restores prev endpoint"
import json, sys
cfg = json.load(open(sys.argv[1]))
ep = next(e for e in cfg["endpoints"] if e["tag"] == "warp-out")
assert ep["peers"][0]["address"] == "engage.cloudflareclient.com"
PYEOF
grep -q "延迟可能明显上升" nyx.sh && ok "latency expectation stated" || bad "latency expectation stated"

echo "ui_saveip final: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
