#!/usr/bin/env bash
# IPv6 完整性测试: 地址族判定 / URL host 格式 / 出站策略对齐 / 降级分支
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh

V4="203.0.113.10"; V6="2001:db8::10"

echo "[addr_family_code/label]"
eq "$(addr_family_code "$V4" "$V6")" "dual" "dual stack"
eq "$(addr_family_code "" "$V6")" "v6only" "pure ipv6"
eq "$(addr_family_code "$V4" "")" "v4only" "ipv4 only"
eq "$(addr_family_code "" "")" "none" "no public addr"
eq "$(addr_family_label "" "$V6")" "纯 IPv6 (无公网 IPv4)" "v6only label"

echo "[is_usable_ipv6]"
is_usable_ipv6 "$V6" && ok "global v6 usable" || bad "global v6 usable"
is_usable_ipv6 "fe80::1" && bad "link-local rejected" || ok "link-local rejected"
is_usable_ipv6 "fd00::1" && bad "ULA rejected" || ok "ULA rejected"
is_usable_ipv6 "::1" && bad "loopback rejected" || ok "loopback rejected"
is_usable_ipv6 "$V4" && bad "ipv4 rejected" || ok "ipv4 rejected"
is_usable_ipv6 "" && bad "empty rejected" || ok "empty rejected"

echo "[url_host_for_ip]"
eq "$(url_host_for_ip "$V6")" "[$V6]" "v6 literal bracketed"
eq "$(url_host_for_ip "[$V6]")" "[$V6]" "already bracketed not doubled"
eq "$(url_host_for_ip "$V4")" "$V4" "v4 as-is"
eq "$(url_host_for_ip "node.example.com")" "node.example.com" "domain as-is"
eq "$(url_host_for_ip "")" "" "empty as-is"
eq "http://$(url_host_for_ip "$V6"):25000/tok/sub.txt" \
   "http://[2001:db8::10]:25000/tok/sub.txt" "subscription URL format"

echo "[normalize_outbound_strategy]"
eq "$(normalize_outbound_strategy prefer_ipv4 "" "$V6")" "prefer_ipv6" "pure v6: prefer_ipv4 -> prefer_ipv6"
eq "$(normalize_outbound_strategy ipv4_only "" "$V6")" "prefer_ipv6" "pure v6: ipv4_only -> prefer_ipv6"
eq "$(normalize_outbound_strategy prefer_ipv6 "" "$V6")" "prefer_ipv6" "pure v6: prefer_ipv6 kept"
eq "$(normalize_outbound_strategy prefer_ipv4 "$V4" "$V6")" "prefer_ipv4" "dual: prefer_ipv4 kept"
eq "$(normalize_outbound_strategy ipv4_only "$V4" "$V6")" "ipv4_only" "dual: ipv4_only kept"
eq "$(normalize_outbound_strategy prefer_ipv6 "$V4" "$V6")" "prefer_ipv6" "dual: prefer_ipv6 kept"
eq "$(normalize_outbound_strategy prefer_ipv6 "$V4" "")" "prefer_ipv4" "v4only: prefer_ipv6 -> prefer_ipv4"
eq "$(normalize_outbound_strategy "" "" "$V6")" "prefer_ipv6" "pure v6: empty defaults then aligns"

echo "[argo_edge_ip_version]"
eq "$(argo_edge_ip_version "" "$V6")" "6" "pure v6 edge 6"
eq "$(argo_edge_ip_version "$V4" "$V6")" "4" "dual edge 4 (unchanged)"
eq "$(argo_edge_ip_version "$V4" "")" "4" "v4only edge 4"
eq "$(argo_edge_ip_version "" "")" "4" "none edge 4 default"

echo "[sub_https_skip_reason]"
eq "$(sub_https_skip_reason 1 "$V4")" "" "mode1+v4: ip cert allowed"
case "$(sub_https_skip_reason 1 "")" in *"仅支持 IPv4"*) ok "pure v6 skip reason explicit" ;; *) bad "pure v6 skip reason explicit" ;; esac
case "$(sub_https_skip_reason 2 "$V4")" in *NAT*) ok "NAT skip reason" ;; *) bad "NAT skip reason" ;; esac
case "$(sub_https_skip_reason 2 "")" in *NAT*) ok "NAT reason wins over no-v4" ;; *) bad "NAT reason wins over no-v4" ;; esac

echo "[static wiring]"
grep -q 'normalize_outbound_strategy "$OUTBOUND_STRATEGY"' nyx.sh \
    && ok "deploy aligns outbound" || bad "deploy aligns outbound"
grep -q 'normalize_outbound_strategy "$strat"' nyx.sh \
    && ok "outbound switch aligns" || bad "outbound switch aligns"
grep -q -- '--listen-v6' nyx.sh && ok "acme standalone listen-v6" || bad "acme standalone listen-v6"
grep -q 'ADDR_FAMILY' nyx.sh && ok "addr family persisted/shown" || bad "addr family persisted/shown"
grep -q 'url_host_for_ip "$server_ipv6"' nyx.sh \
    && ok "sub/direct host via helper" || bad "sub/direct host via helper"
grep -q '%5B${server_ipv6}%5D' nyx.sh \
    && ok "clash import url bracket encoded" || bad "clash import url bracket encoded"
grep -q 'IP 证书加密订阅已跳过' nyx.sh \
    && ok "sub https skip explicit" || bad "sub https skip explicit"
# 双栈存量行为: 默认策略仍 prefer_ipv4, edge 仍 4
grep -q 'OUTBOUND_STRATEGY="${OUTBOUND_STRATEGY:-prefer_ipv4}"' nyx.sh \
    && ok "dual default prefer_ipv4 unchanged" || bad "dual default prefer_ipv4 unchanged"

echo "ipv6: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
