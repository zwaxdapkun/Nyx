#!/usr/bin/env bash
# M1 供应链校验测试: 锁定清单完整性 / download_verified 成功与拒绝路径
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh

echo "[pinned manifest completeness]"
for pair in "sing-box linux-amd64" "sing-box linux-arm64" "sing-box linux-armv7" "sing-box linux-386" \
            "cloudflared linux-amd64" "cloudflared linux-arm64" "cloudflared linux-arm" "cloudflared linux-386" \
            "snell linux-amd64" "snell linux-aarch64" "snell linux-armv7l" "snell linux-i386" \
            "mieru amd64" "mieru arm64" "sudoku linux-amd64" "sudoku linux-arm64" "acme tarball"; do
    set -- $pair
    h=$(pinned_sha256 "$1" "$2")
    if [[ "$h" =~ ^[0-9a-f]{64}$ ]]; then ok "pin $1/$2"; else bad "pin $1/$2 (got=$h)"; fi
done
[ -z "$(pinned_sha256 sing-box linux-riscv64)" ] && ok "unknown arch has no pin" || bad "unknown arch pin"
for v in PIN_SINGBOX_VER PIN_CLOUDFLARED_VER PIN_SNELL_VER PIN_MIERU_VER PIN_SUDOKU_TAG PIN_ACME_VER; do
    [ -n "${!v}" ] && ok "$v=${!v}" || bad "$v empty"
done

echo "[download_verified paths]"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
echo "nyx-test-payload" > "$TMP/src.bin"
GOOD=$(sha256_of "$TMP/src.bin")
if download_verified "file://$TMP/src.bin" "$TMP/out.bin" "$GOOD" 2>/dev/null \
   && [ "$(cat "$TMP/out.bin")" = "nyx-test-payload" ]; then
    ok "correct hash downloads and lands"
else bad "correct hash path"; fi

echo "original" > "$TMP/keep.bin"
if download_verified "file://$TMP/src.bin" "$TMP/keep.bin" \
        "0000000000000000000000000000000000000000000000000000000000000000" 2>/dev/null; then
    bad "wrong hash must fail"
elif [ "$(cat "$TMP/keep.bin")" = "original" ]; then
    ok "wrong hash rejected, existing file untouched"
else bad "wrong hash clobbered existing file"; fi

if download_verified "file://$TMP/src.bin" "$TMP/nope.bin" "" 2>/dev/null; then
    bad "empty pin must fail"
elif [ ! -e "$TMP/nope.bin" ]; then
    ok "empty pin refused, nothing landed"
else bad "empty pin landed a file"; fi

if download_verified "file://$TMP/missing.bin" "$TMP/nope2.bin" "$GOOD" 2>/dev/null; then
    bad "missing source must fail"
elif [ ! -e "$TMP/nope2.bin" ]; then
    ok "download failure lands nothing"
else bad "download failure landed a file"; fi
ls "$TMP"/*.download.* >/dev/null 2>&1 && bad "temp files left behind" || ok "no temp files left"

echo "[no unverified download paths remain]"
if grep -qE 'releases/latest/download|get\.acme\.sh \| sh|api\.github\.com/repos/[^ ]*/releases/latest' nyx.sh; then
    bad "latest/curl-pipe download path remains"
else ok "no latest-tracking or curl|sh paths"; fi

echo "supply_chain: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
