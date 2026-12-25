#!/usr/bin/env bash
# Stage2 测试: status 修复 / 健康检查清单 / 残留清理 / backup-restore / 审计日志 / 连接数
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d); WORK_DIR=$(mktemp -d); UNIT_DIR=$(mktemp -d)
export NYX_SYSTEMD_DIR="$UNIT_DIR"
trap 'rm -rf "$CONF_DIR" "$WORK_DIR" "$UNIT_DIR"' EXIT

echo "[status inactive duplicate fix]"
if grep -q 'is-active "${u}.service" 2>/dev/null || echo "inactive"' nyx.sh; then
    bad "duplicate inactive pattern remains"
else
    ok "no duplicate inactive pattern"
fi
grep -q '\[ -n "$st" \] || st="inactive"' nyx.sh && ok "empty state fallback" || bad "empty state fallback"

echo "[expected_units matrix]"
reset_protocol_flags
eq "$(expected_units)" "" "none selected -> empty"
P_REALITY_VISION=1; P_ARGO=1
eq "$(expected_units)" "nyx-singbox nyx-argo-router nyx-cloudflared" "scheme A units"
reset_protocol_flags; P_SNELL=1; P_SUDOKU=1
eq "$(expected_units)" "nyx-snell nyx-sudoku" "independent only, no singbox/mita"
reset_protocol_flags; P_HY2=1
eq "$(expected_units)" "nyx-singbox" "hy2 only, mita not counted"
reset_protocol_flags; P_MIERU=1
eq "$(expected_units)" "mita" "mieru -> mita"

echo "[cleanup_unselected_residuals]"
reset_protocol_flags; P_REALITY_VISION=1; P_SNELL=1
touch "$UNIT_DIR/nyx-snell.service" "$UNIT_DIR/nyx-sudoku.service" "$UNIT_DIR/nyx-cloudflared.service"
mkdir -p "$UNIT_DIR/mita.service.d"; touch "$UNIT_DIR/mita.service.d/nyx-restart.conf"
cleanup_unselected_residuals >/dev/null 2>&1
[ -f "$UNIT_DIR/nyx-snell.service" ] && ok "selected unit retained" || bad "selected unit retained"
[ ! -f "$UNIT_DIR/nyx-sudoku.service" ] && ok "unselected sudoku unit removed" || bad "sudoku residual"
[ ! -f "$UNIT_DIR/nyx-cloudflared.service" ] && ok "unselected cloudflared unit removed" || bad "cloudflared residual"
[ ! -f "$UNIT_DIR/mita.service.d/nyx-restart.conf" ] && ok "mita drop-in removed when unselected" || bad "mita drop-in residual"
# 无安装标记时不卸载 mita 系统包 (函数不应改动标记文件)
[ ! -f "$CONF_DIR/install-manifest.env" ] && ok "no marker -> mita package untouched" || bad "marker unexpectedly created"

echo "[audit log]"
audit_log "fw-open 443/tcp"
audit_log "fw-close 443/tcp"
eq "$(grep -c 'fw-' "$CONF_DIR/audit.log")" "2" "audit lines appended"
grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}.*fw-open 443/tcp$' "$CONF_DIR/audit.log" \
    && ok "audit timestamp format" || bad "audit timestamp format"
grep -q 'audit_log "fw-open' nyx.sh && grep -q 'audit_log "fw-close' nyx.sh \
    && ok "fw open/close audited" || bad "fw audit wiring"
grep -q 'nyx-audit-' nyx.sh && ok "uninstall report references audit copy" || bad "uninstall audit reference"

echo "[backup / restore roundtrip]"
echo "UUID=test-uuid" > "$CONF_DIR/creds.env"
echo "SUB_PORT=35419" > "$CONF_DIR/ports.env"
echo "info-content" > "$WORK_DIR/info.txt"
BK="$WORK_DIR/backup.tar.gz"
cmd_backup "$BK" >/dev/null 2>&1 && ok "backup created" || bad "backup created"
[ -f "$BK" ] && ok "backup file exists" || bad "backup file exists"
eq "$(stat -c %a "$BK" 2>/dev/null)" "600" "backup chmod 600"
tar -tzf "$BK" | grep -q 'etc-nyx/creds.env' && ok "backup contains creds" || bad "backup contents"
# 篡改现有配置后恢复
echo "UUID=changed" > "$CONF_DIR/creds.env"
cmd_restore "$BK" >/dev/null 2>&1 && ok "restore ok" || bad "restore ok"
eq "$(cat "$CONF_DIR/creds.env")" "UUID=test-uuid" "creds restored"
ls -d "$CONF_DIR".pre-restore-* >/dev/null 2>&1 && ok "pre-restore kept" || bad "pre-restore kept"
rm -rf "$CONF_DIR".pre-restore-*
echo "garbage" > "$WORK_DIR/bad.tar.gz"
cmd_restore "$WORK_DIR/bad.tar.gz" >/dev/null 2>&1 && bad "corrupt backup rejected" || ok "corrupt backup rejected"
eq "$(cat "$CONF_DIR/creds.env")" "UUID=test-uuid" "config untouched after corrupt restore"
cmd_restore >/dev/null 2>&1 && bad "restore without arg rejected" || ok "restore without arg rejected"
cmd_restore "$WORK_DIR/nonexistent.tar.gz" >/dev/null 2>&1 && bad "missing backup rejected" || ok "missing backup rejected"

echo "[connection count]"
FIXTURE='State Recv-Q Send-Q Local Address:Port Peer Address:Port
ESTAB 0 0 10.0.0.1:443 1.2.3.4:50001
ESTAB 0 0 [::]:443 [::ffff:1.2.3.4]:50002
ESTAB 0 0 10.0.0.1:22 1.2.3.4:50003
ESTAB 0 0 10.0.0.1:8443 1.2.3.4:50004'
eq "$(echo "$FIXTURE" | count_established_for_ports 443 8443)" "3" "count only listed ports"
eq "$(echo "$FIXTURE" | count_established_for_ports 9999)" "0" "no match -> 0"

echo "[static: restart / scan warning / cli]"
[ "$(grep -c 'Restart=on-failure' nyx.sh)" -ge 3 ] && ok "Restart=on-failure in service/hop/mita drop-in" || bad "Restart coverage"
grep -q '滥用投诉' nyx.sh && ok "/24 scan abuse warning" || bad "/24 warning"
grep -q '请选择 SNI 获取方式 \[1-4\] (默认 1)' nyx.sh && ok "scan not default" || bad "scan default"
grep -q 'backup)      cmd_backup' nyx.sh && grep -q 'restore)     shift; cmd_restore' nyx.sh \
    && ok "cli dispatch backup/restore" || bad "cli dispatch"
grep -q 'MITA_INSTALLED_BY_NYX' nyx.sh && ok "mita install marker" || bad "mita marker"

echo "stage2: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
