#!/usr/bin/env bash
# v1.0.7: WARP 自定义分流 / 时间同步 / restore --check / 面板遮蔽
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

echo "[normalize_domain_list]"
eq "$(normalize_domain_list 'Example.COM, *.Foo.Bar. ; example.com' t 2>/dev/null)" \
   "example.com,foo.bar" "lowercase/wildcard/dedupe"
WARN=$(normalize_domain_list 'ok.example.com,bad_domain!,nodot,1.2.3.4' t 2>&1 >/dev/null)
eq "$(normalize_domain_list 'ok.example.com,bad_domain!,nodot' t 2>/dev/null)" \
   "ok.example.com" "invalid skipped"
echo "$WARN" | grep -q 'bad_domain' && ok "invalid warned" || bad "invalid warned"
eq "$(normalize_domain_list '' t 2>/dev/null)" "" "empty stays empty"

echo "[resolve_warp_custom_list persistence semantics]"
nyx_setting_set "WARP_EXTRA_DOMAINS" "saved.example.com"
eq "$(resolve_warp_custom_list '' WARP_EXTRA_DOMAINS t)" "saved.example.com" "empty env keeps saved"
eq "$(resolve_warp_custom_list 'none' WARP_EXTRA_DOMAINS t)" "" "none clears"
eq "$(resolve_warp_custom_list 'New.Example.com' WARP_EXTRA_DOMAINS t)" "new.example.com" "explicit wins"

echo "[warp_domain_counts]"
nyx_setting_set "WARP_BASE_DOMAINS" "netflix.com,openai.com"
nyx_setting_set "WARP_EXTRA_DOMAINS" "extra.example.com,netflix.com"
nyx_setting_set "WARP_DIRECT_DOMAINS" "direct.example.com"
eq "$(warp_domain_counts)" "2 1 1" "counts base/effective-extra/direct"

echo "[config gen direct rule first]"
python3 - <<'PYEOF' && ok "direct before warp; default unchanged" || bad "direct before warp"
import json, os, re, subprocess, sys, tempfile
src = open("nyx.sh", encoding="utf-8").read()
block = next(b for b in re.findall(r"<<'PYEOF'\n(.*?)\nPYEOF", src, re.S) if "warp-out" in b and "warp_domains" in b)
base = {k: "0" for k in ["P_ARGO","P_REALITY_GRPC","P_ANYTLS","P_HY2","P_TUIC","P_SS","ENABLE_TFO","hy2_obfs_active"]}
base.update({
 "P_REALITY_VISION":"1","WORK_DIR":"","REALITY_SNI":"www.microsoft.com","TLS_SNI":"www.microsoft.com",
 "OUTBOUND_STRATEGY":"prefer_ipv4","p_rel_v":"20004","uuid_rel_v":"44444444-4444-4444-4444-444444444444",
 "reality_priv":"PRIV","reality_sid":"abcd","warp_domains":"netflix.com,extra.example.com",
 "warp_direct_domains":"netflix.com",
 "WARP_PRIVATE_KEY":"WPRIV=","WARP_PEER_PUB":"WPUB=","WARP_ENDPOINT_HOST":"engage.cloudflareclient.com",
 "WARP_ENDPOINT_PORT":"2408","WARP_ADDR_V4":"172.16.0.2","WARP_ADDR_V6":"","WARP_RESERVED":"",
})
def gen(**kw):
    with tempfile.TemporaryDirectory() as td:
        env = {**os.environ, **base, "WORK_DIR": td, **kw}
        subprocess.run([sys.executable, "-c", block], env=env, check=True)
        return json.load(open(os.path.join(td, "singbox.json")))
rules = gen(warp_active="1")["route"]["rules"]
assert rules[0] == {"domain_suffix": ["netflix.com"], "outbound": "direct"}, rules
assert rules[1]["outbound"] == "warp-out", rules
plain = gen(warp_active="1", warp_direct_domains="")["route"]["rules"]
assert plain == [{"domain_suffix": ["netflix.com", "extra.example.com"], "outbound": "warp-out"}], plain
PYEOF

echo "[time_sync_state]"
eq "$(NYX_TIME_SYNC_OVERRIDE=synced time_sync_state)" "synced" "override synced"
eq "$(NYX_TIME_SYNC_OVERRIDE=unsynced time_sync_label)" "未同步" "label unsynced"
grep -q '系统时间未同步' nyx.sh && ok "doctor warns unsynced" || bad "doctor warns"

echo "[restore --check read-only]"
STAGE=$(mktemp -d); mkdir -p "$STAGE/etc-nyx"
echo "SECRET=1" > "$STAGE/etc-nyx/creds.env"
printf 'NYX_BACKUP_VERSION=1.0.7\nNYX_BACKUP_TIME=2026-12-25T14:50:00+0800\nNYX_BACKUP_HOST=secret-host\n' > "$STAGE/backup-meta.env"
tar -czf "$WORK_DIR/bak.tar.gz" -C "$STAGE" .
BEFORE=$(find "$CONF_DIR" -type f | sort | md5sum)
OUT=$(cmd_restore --check "$WORK_DIR/bak.tar.gz") && ok "check passes" || bad "check passes"
echo "$OUT" | grep -q 'v1.0.7' && ok "shows version" || bad "shows version"
echo "$OUT" | grep -q 'secret-host' && bad "host not shown" || ok "host not shown"
AFTER=$(find "$CONF_DIR" -type f | sort | md5sum)
eq "$BEFORE" "$AFTER" "check modifies nothing"
cmd_restore --check "$WORK_DIR/nope.tar.gz" >/dev/null 2>&1 && bad "missing rejected" || ok "missing rejected"
echo garbage > "$WORK_DIR/bad.tar.gz"
cmd_restore --check "$WORK_DIR/bad.tar.gz" >/dev/null 2>&1 && bad "garbage rejected" || ok "garbage rejected"
rm -rf "$STAGE"

echo "[panel masking]"
eq "$(mask_ipv4 203.0.113.9)" "203.0.*.*" "ipv4 masked"
eq "$(mask_ipv6 2001:db8:1:2::1)" "2001:db8:*:*:*:*:*:*" "ipv6 masked"
eq "$(mask_ipv4 '')" "无" "ipv4 none"
PANEL=$(NYX_LOCAL_IPV4=203.0.113.9 NYX_LOCAL_IPV6=2001:db8:1:2::1 NYX_TIME_SYNC_OVERRIDE=synced print_status_card 2>/dev/null)
echo "$PANEL" | grep -q '203.0.113.9' && bad "panel hides full ipv4" || ok "panel hides full ipv4"
echo "$PANEL" | grep -q '2001:db8:1:2' && bad "panel hides full ipv6" || ok "panel hides full ipv6"
echo "$PANEL" | grep -q 'VPS 与运行状态' && ok "panel header" || bad "panel header"
echo "$PANEL" | grep -q '锁定' && ok "panel pinned versions" || bad "panel pinned"

echo "[panel subscription endpoint]"
printf 'SUB_PORT=8443\n' > "$CONF_DIR/ports.env"
sub_scheme() { echo "https"; }
eq "$(saved_sub_port)" "8443" "saved sub port read"
eq "$(sub_endpoint_label)" "https://*:8443" "endpoint label masked host"
echo $(( $(date +%s) + 720 )) > "$WORK_DIR/nyx-sub.deadline"
eq "$(sub_remaining_label)" "剩余约 12 分钟" "remaining minutes"
PANEL=$(NYX_LOCAL_IPV4=203.0.113.9 NYX_LOCAL_IPV6=2001:db8:1:2::1 NYX_TIME_SYNC_OVERRIDE=synced print_status_card 2>/dev/null)
echo "$PANEL" | grep -q 'https://\*:8443' && ok "panel shows sub https port" || bad "panel shows sub https port"
echo "$PANEL" | grep -q '剩余约 12 分钟' && ok "panel shows sub remaining" || bad "panel shows sub remaining"
rm -f "$CONF_DIR/ports.env" "$WORK_DIR/nyx-sub.deadline"
eq "$(sub_endpoint_label)" "" "no saved port no endpoint"

echo "v107: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
