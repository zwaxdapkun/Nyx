#!/usr/bin/env bash
# 部署前体检 + BBR 支持检测测试: 低配建议矩阵 / 跳过开关 / BBR 支持与不支持分支
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (missing: $2)" ;; esac; }
hasnt() { case "$1" in *"$2"*) bad "$3 (unexpected: $2)" ;; *) ok "$3" ;; esac; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "[preflight parsers]"
printf 'MemTotal:        524288 kB\nMemFree:          10000 kB\n' > "$TMP/meminfo"
eq "$(preflight_mem_mb "$TMP/meminfo")" "512" "meminfo 512MB parsed"
eq "$(preflight_mem_mb "$TMP/nope")" "0" "meminfo missing -> 0"
printf 'processor\t: 0\nmodel name\t: x\nprocessor\t: 1\n' > "$TMP/cpuinfo"
eq "$(preflight_cpu_cores "$TMP/cpuinfo")" "2" "cpuinfo 2 cores parsed"
eq "$(preflight_cpu_cores "$TMP/nope")" "0" "cpuinfo missing -> 0"
disk_mb=$(preflight_disk_mb "$TMP")
case "$disk_mb" in ''|*[!0-9]*) bad "disk numeric (got=$disk_mb)" ;; *) ok "disk numeric" ;; esac
eq "$(preflight_disk_mb "$TMP/nope-xyz")" "0" "disk bad path -> 0"

echo "[kernel <4.9 matrix]"
preflight_kernel_lt_4_9 "4.4.0-210-generic" && ok "4.4 < 4.9" || bad "4.4 < 4.9"
preflight_kernel_lt_4_9 "3.10.0" && ok "3.10 < 4.9" || bad "3.10 < 4.9"
preflight_kernel_lt_4_9 "4.9.0" && bad "4.9 not < 4.9" || ok "4.9 not < 4.9"
preflight_kernel_lt_4_9 "5.15.0-91-generic" && bad "5.15 not < 4.9" || ok "5.15 not < 4.9"
preflight_kernel_lt_4_9 "garbage" && bad "garbage no false alarm" || ok "garbage no false alarm"
preflight_kernel_lt_4_9 "" && bad "empty no false alarm" || ok "empty no false alarm"

echo "[preflight_advice matrix]"
adv=$(preflight_advice 256 5000 6.8.0); has "$adv" "方案 A" "mem 256 -> scheme A advice"
adv=$(preflight_advice 512 5000 6.8.0); has "$adv" "方案 A" "mem 512 boundary -> advice"
adv=$(preflight_advice 513 5000 6.8.0); hasnt "$adv" "方案 A" "mem 513 -> no scheme advice"
adv=$(preflight_advice 2048 100 6.8.0); has "$adv" "磁盘可用 100MB" "disk 100 -> warning"
adv=$(preflight_advice 2048 499 6.8.0); has "$adv" "磁盘" "disk 499 boundary -> warning"
adv=$(preflight_advice 2048 500 6.8.0); hasnt "$adv" "磁盘" "disk 500 -> no warning"
adv=$(preflight_advice 2048 5000 4.4.0); has "$adv" "BBR 不可用" "kernel 4.4 -> BBR note"
adv=$(preflight_advice 256 100 4.4.0)
eq "$(printf '%s\n' "$adv" | grep -c .)" "3" "all three advices together"
adv=$(preflight_advice 2048 5000 6.8.0); eq "$adv" "" "healthy host -> no advice"
adv=$(preflight_advice 0 0 ""); eq "$adv" "" "unknown values -> no false advice"

echo "[preflight_check summary + skip switch]"
out=$(NYX_MEMINFO_FILE="$TMP/meminfo" NYX_CPUINFO_FILE="$TMP/cpuinfo" \
      NYX_DISK_PATH="$TMP" NYX_KERNEL_RELEASE="4.4.0" NYX_SKIP_PREFLIGHT=0 preflight_check)
has "$out" "部署前体检" "summary line printed"
has "$out" "内存 512MB" "summary mem"
has "$out" "CPU 2 核" "summary cpu"
has "$out" "内核 4.4.0" "summary kernel"
has "$out" "方案 A" "summary carries low-mem advice"
out=$(NYX_SKIP_PREFLIGHT=1 preflight_check); eq "$out" "" "NYX_SKIP_PREFLIGHT=1 skips silently"
NYX_SKIP_PREFLIGHT=1 preflight_check; eq "$?" "0" "skip returns 0 (non-blocking)"
grep -A30 '^interactive_wizard()' nyx.sh | grep -q 'preflight_check' \
    && ok "wizard calls preflight (visible, not cleared)" || bad "wizard calls preflight (visible, not cleared)"

echo "[bbr_supported]"
printf 'reno cubic bbr\n' > "$TMP/avail-bbr"
printf 'reno cubic\n' > "$TMP/avail-nobbr"
printf 'bbr2 cubic\n' > "$TMP/avail-bbr2"
bbr_supported "$TMP/avail-bbr" && ok "avail with bbr -> supported" || bad "avail with bbr"
bbr_supported "$TMP/avail-nobbr" && bad "avail without bbr" || ok "avail without bbr -> unsupported"
bbr_supported "$TMP/avail-bbr2" && bad "bbr2 is not bbr" || ok "bbr2 is not bbr"
bbr_supported "$TMP/nope" && bad "avail missing" || ok "avail missing -> unsupported"

echo "[optimize_network branches]"
# stub sysctl/modprobe so no host state is touched; SYSCTL_CONF/CONF_DIR in tmp
mkdir -p "$TMP/bin"
printf '#!/bin/sh\necho cubic\nexit 0\n' > "$TMP/bin/sysctl"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/modprobe"
chmod +x "$TMP/bin/sysctl" "$TMP/bin/modprobe"
run_opt() { # $1=avail fixture $2=current cc
    rm -rf "$TMP/conf" "$TMP/sysctl.d"; mkdir -p "$TMP/conf"
    printf '%s\n' "$2" > "$TMP/cc"
    PATH="$TMP/bin:$PATH" CONF_DIR="$TMP/conf" SYSCTL_CONF="$TMP/sysctl.d/99-nyx-net.conf" \
    NYX_OPT_NET_FORCE=1 NYX_TCP_AVAIL_CC_FILE="$1" NYX_TCP_CC_FILE="$TMP/cc" \
    NYX_MEMINFO_FILE="$TMP/meminfo" optimize_network 0 2>&1
}
out=$(run_opt "$TMP/avail-bbr" bbr)
grep -q '^net.ipv4.tcp_congestion_control = bbr$' "$TMP/sysctl.d/99-nyx-net.conf" \
    && ok "supported: bbr line written" || bad "supported: bbr line written"
has "$out" "BBR 已生效" "supported+active -> success report"
out=$(run_opt "$TMP/avail-bbr" cubic)
has "$out" "降级" "supported but not active -> degraded report"
out=$(run_opt "$TMP/avail-nobbr" cubic)
has "$out" "不支持 BBR" "unsupported -> explicit skip note"
has "$out" "无 BBR" "unsupported -> final report"
if grep -q 'tcp_congestion_control' "$TMP/sysctl.d/99-nyx-net.conf"; then
    bad "unsupported: no bbr config written"
else
    ok "unsupported: no bbr config written"
fi
grep -q '^net.core.default_qdisc = fq$' "$TMP/sysctl.d/99-nyx-net.conf" \
    && ok "unsupported: other tuning still written" || bad "unsupported: other tuning still written"
grep -q '^net.ipv4.tcp_mtu_probing = 1$' "$TMP/sysctl.d/99-nyx-net.conf" \
    && ok "unsupported: mtu probing kept" || bad "unsupported: mtu probing kept"
[ -f "$TMP/conf/sysctl-backup.env" ] && ok "sysctl snapshot still taken (uninstall restore intact)" \
    || bad "sysctl snapshot still taken"


echo "[banner / preflight placement]"
banner_out=$(print_banner)
hasnt "$banner_out" '\033' "banner has no literal escape residue"
# 体检必须在向导 clear+print_banner 之后打印, 选方案前看得见; deploy_all 不再提前打印
wizard_body=$(sed -n '/^interactive_wizard()/,/^}/p' nyx.sh)
clear_line=$(printf '%s\n' "$wizard_body" | grep -n '^    clear$' | head -1 | cut -d: -f1)
pf_line=$(printf '%s\n' "$wizard_body" | grep -n 'preflight_check' | tail -1 | cut -d: -f1)
[ -n "$clear_line" ] && [ -n "$pf_line" ] && [ "$pf_line" -gt "$clear_line" ] \
    && ok "preflight printed after wizard clear+banner" || bad "preflight printed after wizard clear+banner"
deploy_body=$(sed -n '/^deploy_all()/,/^    interactive_wizard/p' nyx.sh)
hasnt "$deploy_body" "preflight_check" "deploy_all does not print preflight before wizard"
pf_calls=$(grep -c '^        preflight_check$\|^    preflight_check$' nyx.sh)
eq "$pf_calls" "2" "preflight called once per mode (auto + interactive)"

echo "preflight assertions: pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
