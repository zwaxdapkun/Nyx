#!/usr/bin/env bash
# Nyx 自动化回归测试入口: 本地与 CI 共用
set -u
cd "$(dirname "$0")/.."
fail=0

echo "== bash syntax =="
bash -n nyx.sh && echo "  ok - bash -n" || fail=1

echo "== shellcheck (advisory) =="
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -S error nyx.sh && echo "  ok - shellcheck error level" || fail=1
else
    echo "  skip - shellcheck not installed"
fi

echo "== hy2 helpers =="
bash tests/test_hy2_helpers.sh || fail=1

echo "== supply chain =="
bash tests/test_supply_chain.sh || fail=1

echo "== m2 uninstall/failure-visibility =="
bash tests/test_m2_uninstall.sh || fail=1

echo "== warp unlock =="
bash tests/test_warp.sh || fail=1

echo "== ip cert https sub =="
bash tests/test_ipcert.sh || fail=1

echo "== stage2 cleanup/enhance =="
bash tests/test_stage2.sh || fail=1

echo "== preflight / bbr =="
bash tests/test_preflight.sh || fail=1

echo "== ipv6 completeness =="
bash tests/test_ipv6.sh || fail=1

echo "== doctor read-only diagnostics =="
bash tests/test_doctor.sh || fail=1

echo "== v1.0.7 warp domains/panel/restore-check =="
bash tests/test_v107.sh || fail=1

echo "== v1.0.8 self-update atomic replace =="
bash tests/test_v108.sh || fail=1

echo "== v1.1.0 slim batch1 helpers =="
bash tests/test_v110_slim.sh || fail=1

echo "== v1.1.0 reality own domain =="
bash tests/test_v110_reality_own.sh || fail=1

echo "== v1.1.0 ui + save-ip =="
bash tests/test_v110_ui_saveip.sh || fail=1

echo "== v1.1.0 convenience batch ==="
bash tests/test_v110_convenience.sh || fail=1

echo "== v1.2.0 naiveproxy =="
bash tests/test_v120_naive.sh || fail=1

echo "== wording audit ==="
bash tests/test_wording.sh || fail=1

echo "== config generation =="
python3 tests/test_config_gen.py || fail=1

echo "== version format =="
grep -qE '^NYX_VERSION="[0-9]+\.[0-9]+\.[0-9]+"' nyx.sh \
    && echo "  ok - NYX_VERSION semver" || { echo "  FAIL - NYX_VERSION"; fail=1; }

[ $fail -eq 0 ] && echo "ALL TESTS PASSED" || echo "TESTS FAILED"
exit $fail
