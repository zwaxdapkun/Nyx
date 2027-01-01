#!/usr/bin/env bash
# v1.1.0 瘦身第一批回归: 防火墙共用函数 / 面板边框 / WARP 计数描述 (行为不变)
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
eq()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got=$1 want=$2)"; }

export NYX_SOURCE_ONLY=1
# shellcheck disable=SC1091
source ./nyx.sh

TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
LOG="$TD/calls.log"; : > "$LOG"
UFW_ACTIVE=1; FW_ACTIVE=1; IPT_CHECK_FAIL=1; DEL_LEFT=0
ufw() {
    echo "ufw $*" >> "$LOG"
    [ "$1" = "status" ] && { [ "$UFW_ACTIVE" = "1" ] && echo "Status: active" || echo "Status: inactive"; }
    return 0
}
firewall-cmd() { echo "firewall-cmd $*" >> "$LOG"; return 0; }
systemctl() {
    echo "systemctl $*" >> "$LOG"
    [ "$FW_ACTIVE" = "1" ]
}
iptables() {
    echo "iptables $*" >> "$LOG"
    case " $* " in
        *" -C "*)
            if [ "$DEL_LEFT" -gt 0 ]; then DEL_LEFT=$((DEL_LEFT - 1)); return 0; fi
            [ "$IPT_CHECK_FAIL" = "1" ] && return 1 || return 0 ;;
    esac
    return 0
}
ip6tables() { echo "ip6tables $*" >> "$LOG"; return 0; }

echo "[fw_allow_port / fw_remove_port]"
fw_allow_port "31000:31080/udp" "31000-31080/udp"
grep -qx "ufw allow 31000:31080/udp" "$LOG" && ok "ufw allow colon range" || bad "ufw allow colon range"
grep -qx "firewall-cmd --zone=public --add-port=31000-31080/udp" "$LOG" && ok "firewalld add dash range" || bad "firewalld add dash range"
grep -qx "firewall-cmd --zone=public --permanent --add-port=31000-31080/udp" "$LOG" && ok "firewalld permanent add" || bad "firewalld permanent add"
: > "$LOG"
fw_remove_port "443/tcp" "443/tcp"
grep -qx "ufw delete allow 443/tcp" "$LOG" && ok "ufw delete allow" || bad "ufw delete allow"
grep -qx "firewall-cmd --zone=public --permanent --remove-port=443/tcp" "$LOG" && ok "firewalld permanent remove" || bad "firewalld permanent remove"
UFW_ACTIVE=0; FW_ACTIVE=0; : > "$LOG"
fw_allow_port "443/tcp" "443/tcp"
grep -q "ufw allow" "$LOG" && bad "inactive ufw skipped" || ok "inactive ufw skipped"
grep -q "firewall-cmd" "$LOG" && bad "inactive firewalld skipped" || ok "inactive firewalld skipped"
UFW_ACTIVE=1; FW_ACTIVE=1

echo "[fw_ensure_rule / fw_delete_rule]"
IPT_CHECK_FAIL=1; : > "$LOG"
fw_ensure_rule iptables -I INPUT -p tcp --dport 443 -j ACCEPT
grep -qx "iptables -C INPUT -p tcp --dport 443 -j ACCEPT" "$LOG" && ok "ensure checks first" || bad "ensure checks first"
grep -qx "iptables -I INPUT -p tcp --dport 443 -j ACCEPT" "$LOG" && ok "ensure inserts when absent" || bad "ensure inserts when absent"
IPT_CHECK_FAIL=0; : > "$LOG"
fw_ensure_rule iptables -I INPUT -p tcp --dport 443 -j ACCEPT
grep -q "iptables -I" "$LOG" && bad "ensure skips when present" || ok "ensure skips when present"
IPT_CHECK_FAIL=1; : > "$LOG"
fw_ensure_rule iptables -A -t nat PREROUTING -p udp --dport 31000:31080 -j REDIRECT --to-ports 20007
grep -qx "iptables -t nat -C PREROUTING -p udp --dport 31000:31080 -j REDIRECT --to-ports 20007" "$LOG" && ok "nat check arg order" || bad "nat check arg order"
grep -qx "iptables -t nat -A PREROUTING -p udp --dport 31000:31080 -j REDIRECT --to-ports 20007" "$LOG" && ok "nat append arg order" || bad "nat append arg order"
DEL_LEFT=2; : > "$LOG"
fw_delete_rule iptables INPUT -p tcp --dport 443 -j ACCEPT && ok "delete loop rc0" || bad "delete loop rc0"
eq "$(grep -c 'iptables -D INPUT' "$LOG")" "2" "delete loop removes duplicates"
DEL_LEFT=1; : > "$LOG"
fw_delete_rule iptables -t nat PREROUTING -p udp --dport 31000:31080 -j REDIRECT --to-ports 20007
grep -qx "iptables -t nat -D PREROUTING -p udp --dport 31000:31080 -j REDIRECT --to-ports 20007" "$LOG" && ok "nat delete arg order" || bad "nat delete arg order"

echo "[panel helpers exact output]"
eq "$(panel_top '标题')" "$(echo -e "${BRAND}╭─ 标题${NC}")" "panel_top"
eq "$(panel_bottom)" "$(echo -e "${DIM}╰$(printf '─%.0s' $(seq 1 70))${NC}")" "panel_bottom default 70"
eq "$(panel_bottom 72)" "$(echo -e "${DIM}╰$(printf '─%.0s' $(seq 1 72))${NC}")" "panel_bottom 72"

echo "[warp_domain_desc]"
warp_domain_counts() { echo "12 3 1"; }
eq "$(warp_domain_desc)" "基础 12 / 追加 3 / 直连例外 1" "desc format"

echo "[static: single definitions, no leftover inline copies]"
eq "$(grep -c '^fw_ufw_active()' nyx.sh)" "1" "fw_ufw_active defined once"
eq "$(grep -c 'ufw status' nyx.sh)" "1" "ufw status check only in helper"
eq "$(grep -c 'def proxy_block' nyx.sh)" "1" "proxy_block defined once"
grep -q 'blk = f"""' nyx.sh && bad "no inline clash blk f-strings" || ok "no inline clash blk f-strings"

echo "v110_slim: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
