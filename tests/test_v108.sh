#!/usr/bin/env bash
# v1.0.8: 自更新原子替换回归 (禁止 cp 原地覆盖运行中的脚本自身)
set -u
cd "$(dirname "$0")/.."
REPO="$PWD"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

TD=$(mktemp -d)
trap 'rm -rf "$TD"' EXIT

echo "[static: no in-place overwrite of running script]"
if grep -nE 'cp[[:space:]][^#]*"(\$BIN_LINK|\$\{BIN_LINK\})"[[:space:]]*$' nyx.sh >/dev/null; then
    bad "no cp onto BIN_LINK"
else
    ok "no cp onto BIN_LINK"
fi
if grep -nE 'curl[^#]*-o[[:space:]]*"(\$BIN_LINK|\$\{BIN_LINK\})"' nyx.sh >/dev/null; then
    bad "no curl -o BIN_LINK"
else
    ok "no curl -o BIN_LINK"
fi
grep -q 'mv -f "$tmp" "$dest"' nyx.sh && ok "atomic rename helper present" || bad "atomic rename helper present"
awk '/^cmd_self_update\(\)/,/^}/' nyx.sh | grep -q 'exit 0' \
    && ok "self-update exits after success" || bad "self-update exits after success"

echo "[simulate self-update replacing running script]"
mkdir -p "$TD/bin" "$TD/work"
cat > "$TD/new_nyx.sh" <<'EOF'
#!/usr/bin/env bash
# NEW VERSION MARKER
new_only_function() {
    local x="fragment"
    echo "FRAGMENT_EXECUTED $x"
    return 0
}
echo "new script body"
EOF
# 旧脚本: 运行中调用 cmd_self_update 把自身替换为新脚本;
# 替换后若进程继续读脚本, 会打印 FRAGMENT_SHOULD_NOT_PRINT 或碎片报错
cat > "$TD/bin/nyx" <<EOF
#!/usr/bin/env bash
export NYX_SOURCE_ONLY=1
source "$REPO/nyx.sh"
BIN_LINK="$TD/bin/nyx"
WORK_DIR="$TD/work"
get_github_latest_tag() { echo "v9.9.9"; }
curl() {
    local out="" prev=""
    for a in "\$@"; do [ "\$prev" = "-o" ] && out="\$a"; prev="\$a"; done
    echo "deadbeef  nyx.sh" > "\$out"
}
download_verified() { cp -f "$TD/new_nyx.sh" "\$2"; }
cmd_self_update
echo "FRAGMENT_SHOULD_NOT_PRINT"
EOF
chmod +x "$TD/bin/nyx"
OUT=$(bash "$TD/bin/nyx" 2>&1); RC=$?
[ $RC -eq 0 ] && ok "exit code 0" || bad "exit code 0 (rc=$RC)"
echo "$OUT" | grep -q '已安全更新至 v9.9.9' && ok "success message" || bad "success message"
echo "$OUT" | grep -q 'FRAGMENT' && bad "no fragment execution" || ok "no fragment execution"
echo "$OUT" | grep -qE 'can only be used in a function|can only .return.|syntax error' \
    && bad "no fragment errors" || ok "no fragment errors"
cmp -s "$TD/bin/nyx" "$TD/new_nyx.sh" && ok "new file content complete" || bad "new file content complete"
[ -f "$TD/bin/nyx.bak" ] && ok "backup kept" || bad "backup kept"

echo "[failure path returns, does not exit]"
OUT2=$(
    export NYX_SOURCE_ONLY=1
    # shellcheck disable=SC1091
    source ./nyx.sh
    BIN_LINK="$TD/bin/nyx2"; WORK_DIR="$TD/work"
    echo "old" > "$BIN_LINK"
    get_github_latest_tag() { echo "v9.9.9"; }
    curl() {
        local out="" prev=""
        for a in "$@"; do [ "$prev" = "-o" ] && out="$a"; prev="$a"; done
        echo "deadbeef  nyx.sh" > "$out"
    }
    download_verified() { return 1; }
    cmd_self_update; echo "RETURNED rc=$?"
)
echo "$OUT2" | grep -q 'RETURNED rc=1' && ok "failure returns 1" || bad "failure returns 1"
[ "$(cat "$TD/bin/nyx2")" = "old" ] && ok "failure keeps old file" || bad "failure keeps old file"

echo "[install_self_cli atomic replace changes inode]"
OUT3=$(
    export NYX_SOURCE_ONLY=1
    # shellcheck disable=SC1091
    source ./nyx.sh
    BIN_LINK="$TD/bin/nyx3"
    echo "stale" > "$BIN_LINK"
    before=$(stat -c %i "$BIN_LINK")
    install_self_cli
    after=$(stat -c %i "$BIN_LINK")
    [ "$before" != "$after" ] && echo "INODE_CHANGED"
    cmp -s "$BIN_LINK" ./nyx.sh && echo "CONTENT_MATCH"
)
echo "$OUT3" | grep -q 'INODE_CHANGED' && ok "inode changed (rename, not truncate)" || bad "inode changed"
echo "$OUT3" | grep -q 'CONTENT_MATCH' && ok "installed content matches" || bad "installed content matches"

echo "test_v108: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
