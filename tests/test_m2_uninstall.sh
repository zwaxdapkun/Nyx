#!/usr/bin/env bash
# M2 测试: 安装标记 / sysctl 快照还原 / sub-on 参数校验 / 卸载与失败可见静态断言
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d)
trap 'rm -rf "$CONF_DIR"' EXIT

echo "[manifest roundtrip]"
manifest_set "ACME_INSTALLED_BY_NYX" "1"
manifest_set "ACME_DOMAIN" "example.com"
eq "$(manifest_get ACME_INSTALLED_BY_NYX)" "1" "acme marker"
eq "$(manifest_get ACME_DOMAIN)" "example.com" "acme domain"
eq "$(manifest_get NOPE)" "" "missing key empty"

echo "[sysctl snapshot/restore with stub]"
STUB=$(mktemp -d)
cat > "$STUB/sysctl" <<'EOF'
#!/usr/bin/env bash
# stub: -n key -> fake value; -w k=v -> record
if [ "$1" = "-n" ]; then echo "fake-$2"; exit 0; fi
if [ "$1" = "-w" ]; then echo "$2" >> "$SYSCTL_STUB_LOG"; exit 0; fi
exit 0
EOF
chmod +x "$STUB/sysctl"
export SYSCTL_STUB_LOG="$STUB/writes.log"; : > "$SYSCTL_STUB_LOG"
PATH="$STUB:$PATH" snapshot_sysctl
[ -f "$CONF_DIR/sysctl-backup.env" ] && ok "snapshot file created" || bad "snapshot file"
eq "$(grep -c '=' "$CONF_DIR/sysctl-backup.env")" "16" "snapshot covers 16 keys"
PATH="$STUB:$PATH" snapshot_sysctl
eq "$(grep -c '=' "$CONF_DIR/sysctl-backup.env")" "16" "second snapshot keeps original"
PATH="$STUB:$PATH" restore_sysctl && ok "restore returns 0" || bad "restore rc"
eq "$(wc -l < "$SYSCTL_STUB_LOG" | tr -d ' ')" "16" "restore writes back 16 keys"
rm -f "$CONF_DIR/sysctl-backup.env"
PATH="$STUB:$PATH" restore_sysctl && bad "no snapshot must return 1" || ok "no snapshot returns 1"
rm -rf "$STUB"

echo "[cmd_sub_on validation]"
cmd_sub_on abc >/dev/null 2>&1 && bad "non-numeric mins" || ok "non-numeric mins rejected"
cmd_sub_on 0 >/dev/null 2>&1 && bad "zero mins" || ok "zero mins rejected"
cmd_sub_on 99999 >/dev/null 2>&1 && bad "huge mins" || ok "huge mins rejected"

echo "[static assertions]"
grep -q '"nyx-hy2-hop" "nyx-site")' nyx.sh && ok "hop unit in stop list" || bad "hop unit stop list"
grep -q 'nyx-sub.deadline' nyx.sh && ok "sub timeout auto-revoke wired" || bad "sub revoke"
grep -q '卸载报告' nyx.sh && grep -q '保留项' nyx.sh && ok "uninstall report sections" || bad "uninstall report"
grep -q '健康检查' nyx.sh && ok "deploy health check" || bad "health check"
grep -q 'NYX_FW_ROLLBACK_FAILED' nyx.sh && ok "firewall rollback failure tracking" || bad "fw tracking"
if grep -q '无痕清理' nyx.sh; then bad "absolute uninstall claim remains"; else ok "no absolute uninstall claim"; fi

echo "m2: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
