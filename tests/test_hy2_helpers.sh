#!/usr/bin/env bash
# Hy2 补强助手单元测试: 设置持久化 / obfs 开关解析矩阵 / 跳跃区间校验与随机生成
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()   { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
CONF_DIR=$(mktemp -d)
trap 'rm -rf "$CONF_DIR"' EXIT

echo "[settings roundtrip]"
nyx_setting_set "HY2_OBFS_ENABLED" "1"
eq "$(nyx_setting_get HY2_OBFS_ENABLED)" "1" "set/get 1"
nyx_setting_set "HY2_OBFS_ENABLED" "0"
eq "$(nyx_setting_get HY2_OBFS_ENABLED)" "0" "overwrite 0"
eq "$(grep -c '^HY2_OBFS_ENABLED=' "$CONF_DIR/settings.env")" "1" "no duplicate keys"
eq "$(stat -c %a "$CONF_DIR/settings.env")" "600" "settings.env chmod 600"

echo "[resolve_hy2_obfs matrix]"
rm -f "$CONF_DIR/settings.env"
HY2_OBFS="1" KEEP_CREDS=1; eq "$(resolve_hy2_obfs 1)" "1" "explicit 1 wins"
HY2_OBFS="0" KEEP_CREDS=1; eq "$(resolve_hy2_obfs 0)" "0" "explicit 0 wins"
HY2_OBFS=""  KEEP_CREDS=1; eq "$(resolve_hy2_obfs 1)" "0" "upgrade keep-creds stays off"
HY2_OBFS=""  KEEP_CREDS=1; eq "$(resolve_hy2_obfs 0)" "1" "fresh install default on"
HY2_OBFS=""  KEEP_CREDS=0; eq "$(resolve_hy2_obfs 1)" "1" "no-keep reinstall default on"
nyx_setting_set "HY2_OBFS_ENABLED" "1"
HY2_OBFS=""  KEEP_CREDS=1; eq "$(resolve_hy2_obfs 1)" "1" "saved setting wins over upgrade default"
nyx_setting_set "HY2_OBFS_ENABLED" "0"
HY2_OBFS=""  KEEP_CREDS=1; eq "$(resolve_hy2_obfs 0)" "0" "saved off respected"

echo "[validate_hop_range]"
validate_hop_range 20000 20080 && ok "normal range" || bad "normal range"
validate_hop_range 1024 65535 && bad "width cap" || ok "width cap rejects huge"
validate_hop_range 20080 20000 && bad "reversed" || ok "reversed rejected"
validate_hop_range 80 200 && bad "low port" || ok "low port rejected"
validate_hop_range abc def && bad "non-numeric" || ok "non-numeric rejected"
validate_hop_range 65000 66000 && bad "overflow" || ok "overflow rejected"

echo "[gen_random_hop_range properties x200]"
prop_fail=0
for _ in $(seq 1 200); do
    r=$(gen_random_hop_range "23456 34567")
    a=${r%-*}; b=${r#*-}
    [ $((b - a)) -eq 80 ] || prop_fail=1
    [ "$a" -ge 20000 ] && [ "$b" -le 55000 ] || prop_fail=1
    { [ 23456 -ge "$a" ] && [ 23456 -le "$b" ]; } && prop_fail=1
    { [ 34567 -ge "$a" ] && [ 34567 -le "$b" ]; } && prop_fail=1
done
[ $prop_fail -eq 0 ] && ok "width=80, in bounds, avoids used ports" || bad "random range properties"

echo "[qr plaintext removal]"
if grep -q 'URI:.*target_uri' nyx.sh; then bad "nyx qr must not echo URI"; else ok "nyx qr does not echo URI"; fi

echo "helpers: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
