#!/bin/bash
# ==============================================================================
#  _   _
# | \ | |_   ___  __
# |  \| | | | \ \/ /   Nyx - 模块化按需代理部署与隐蔽运维套件
# | |\  | |_| |>  <    轻量克制 · 协议自选 · SNI智能优选 · 安全无痕
# |_| \_|\__, /_/\_\
#        |___/
# ==============================================================================
# 适用环境：普通 Linux VPS / NAT VPS | 常规跨境线路深度优化
# 核心特性：
#   1. 协议自由多选（4套快捷方案 + 10协议按需组合），绝不冗余安装
#   2. 内置自主设计的 Reality 伪装域名 (SNI) 智能优选引擎：
#      - 全球高质大站并发体检 (TLS1.3 + H2 + X25519 + 证书合规 + 实时延迟)
#      - 本机同网段 /24 隐蔽邻居扫描 (防撞车、极低延迟、真隐蔽)
#      - 自定义域名合规深度体检 + 一键无损热更换 Reality SNI
#   3. 双模式部署：交互式中文向导 + 环境变量无交互一键部署 (支持 SNI=auto)
#   4. 证书双模式：零配置自签证书 / 自有域名 ACME 正式证书自动续期
#   5. Argo 双模式：Cloudflare 固定隧道 (Token) / 临时隧道自动切换
#   6. 运维与版本：语义化版本号 | 在线安全自更新 (语法预检) | Systemd 自启
#      独立凭证隔离 | 限时自动关闭安全订阅 | 卸载自动回滚防火墙与端口跳跃
# ==============================================================================

set -u
export PATH=$PATH:/usr/local/bin:/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin

# ------------------------------------------------------------------------------
# 版本与仓库元数据（每次迭代升级仅需递增 NYX_VERSION 与 NYX_BUILD_DATE）
# ------------------------------------------------------------------------------
NYX_VERSION="1.0.1"
NYX_BUILD_DATE="2026-12-22"
NYX_CHANNEL="stable"
# 【上传到你的 GitHub 仓库后，请将下方链接修改为你的仓库 Raw 地址】
REPO_RAW_URL="https://raw.githubusercontent.com/YOUR_GITHUB_USER/Nyx/main/nyx.sh"

# 全局路径规范（100% 统一为 Nyx 命名空间）
WORK_DIR="/opt/nyx"
CONF_DIR="/etc/nyx"
WEB_ROOT="/var/www/nyx"
BIN_LINK="/usr/local/bin/nyx"
SYSCTL_CONF="/etc/sysctl.d/99-nyx-net.conf"

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
PURPLE='\033[0;35m'
BOLD='\033[1m'
NC='\033[0m'

# ------------------------------------------------------------------------------
# 环境变量默认值（支持无交互一键部署）
# 示例：AUTO_MODE=1 PROTOCOLS="A" SNI="auto" bash nyx.sh
# ------------------------------------------------------------------------------
AUTO_MODE="${AUTO_MODE:-0}"
VPS_MODE="${VPS_MODE:-}"
NAT_SUB_PORT="${NAT_SUB_PORT:-}"
PROTOCOLS="${PROTOCOLS:-}"
CERT_MODE="${CERT_MODE:-}"                 # self | acme
ACME_DOMAIN="${ACME_DOMAIN:-}"
REALITY_SNI="${SNI:-${REALITY_SNI:-}}"     # 具体域名 或 "auto" 自动优选
ARGO_TOKEN="${ARGO_TOKEN:-}"
ARGO_DOMAIN="${ARGO_DOMAIN:-}"
ENABLE_TFO="${ENABLE_TFO:-}"               # 0 | 1
HY2_HOP_RANGE="${HY2_HOP_RANGE:-}"         # 例如 32000-32050 或 none
OUTBOUND_STRATEGY="${OUTBOUND_STRATEGY:-}" # prefer_ipv4 | prefer_ipv6 | ipv4_only
SUB_TIMEOUT="${SUB_TIMEOUT:-}"             # 900 | 0
KEEP_CREDS="${KEEP_CREDS:-}"               # 1 | 0

# ------------------------------------------------------------------------------
# 品牌横幅与基础工具
# ------------------------------------------------------------------------------
print_banner() {
    echo -e "${PURPLE}${BOLD}"
    cat <<'EOF'
   _   _
  | \ | |_   ___  __
  |  \| | | | \ \/ /   Nyx Modular Proxy Suite
  | |\  | |_| |>  <    Stealth · Modular · Fast
  |_| \_|\__, /_/\_\
         |___/
EOF
    echo -e "${NC}${CYAN}  Version: v${NYX_VERSION} (${NYX_CHANNEL}) | Build: ${NYX_BUILD_DATE}${NC}"
    echo -e "${CYAN}========================================================================${NC}"
}

check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo -e "${RED}错误：请使用 root 权限运行 Nyx (sudo -i 或 sudo bash $0)${NC}"
        exit 1
    fi
}

has_systemd() {
    command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]
}

prompt_read() {
    local prompt_text="$1"
    local var_name="$2"
    local input_val=""
    if [ -t 0 ]; then
        read -rp "$prompt_text" input_val
    elif [ -r /dev/tty ]; then
        read -rp "$prompt_text" input_val </dev/tty
    else
        input_val=""
    fi
    printf -v "$var_name" '%s' "$input_val"
}

install_self_cli() {
    local src_path=""
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
        src_path=$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "")
    fi
    if [ -n "$src_path" ] && [ -f "$src_path" ] && [ "$src_path" != "$BIN_LINK" ] && [[ "$src_path" != /dev/fd/* ]]; then
        cp -f "$src_path" "$BIN_LINK"
        chmod +x "$BIN_LINK"
    elif [ ! -x "$BIN_LINK" ] && [[ "$REPO_RAW_URL" != *"YOUR_GITHUB_USER"* ]]; then
        curl -fsSL "$REPO_RAW_URL" -o "$BIN_LINK" 2>/dev/null && chmod +x "$BIN_LINK" || true
    fi
}

show_progress() {
    local pct=$1
    local msg="$2"
    local width=30
    local filled=$((pct * width / 100))
    local empty=$((width - filled))
    local bar_filled="" bar_empty=""
    [ $filled -gt 0 ] && bar_filled=$(printf "%${filled}s" | tr ' ' '=')
    [ $empty -gt 0 ] && bar_empty=$(printf "%${empty}s" | tr ' ' '.')
    printf "\r\033[K${CYAN}[${GREEN}${bar_filled}${NC}${bar_empty}${CYAN}] ${YELLOW}%3d%%${NC} - %s" "$pct" "$msg"
}

install_deps() {
    local deps=("curl" "tar" "unzip" "python3" "openssl" "jq")
    local missing=()
    for dep in "${deps[@]}"; do
        command -v "$dep" >/dev/null 2>&1 || missing+=("$dep")
    done
    [ ${#missing[@]} -eq 0 ] && return 0

    show_progress 8 "正在安装缺失依赖: ${missing[*]}..."
    if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq >/dev/null 2>&1
        apt-get install -y -qq "${missing[@]}" iproute2 socat cron >/dev/null 2>&1
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q "${missing[@]}" iproute socat cronie >/dev/null 2>&1
    elif command -v yum >/dev/null 2>&1; then
        yum install -y -q "${missing[@]}" iproute socat cronie >/dev/null 2>&1
    elif command -v apk >/dev/null 2>&1; then
        apk update >/dev/null 2>&1
        apk add -q "${missing[@]}" iproute2 socat >/dev/null 2>&1
    fi
}

get_github_latest_tag() {
    local repo="$1"
    local fallback="$2"
    local final_url tag
    final_url=$(curl -fsSLI --connect-timeout 8 -o /dev/null -w '%{url_effective}' "https://github.com/${repo}/releases/latest" 2>/dev/null || true)
    tag="${final_url##*/}"
    if [[ -n "$tag" && "$tag" != "latest" && "$tag" != *"github.com"* ]]; then
        echo "$tag"
    else
        echo "$fallback"
    fi
}

detect_arch() {
    case "$(uname -m)" in
        x86_64|x64|amd64)
            ARCH_SB="linux-amd64"; ARCH_CF="linux-amd64"; ARCH_SNELL="linux-amd64"
            ARCH_MITA="amd64"; ARCH_SUDOKU="linux-amd64" ;;
        aarch64|arm64|armv8)
            ARCH_SB="linux-arm64"; ARCH_CF="linux-arm64"; ARCH_SNELL="linux-aarch64"
            ARCH_MITA="arm64"; ARCH_SUDOKU="linux-arm64" ;;
        armv7l)
            ARCH_SB="linux-armv7"; ARCH_CF="linux-arm"; ARCH_SNELL="linux-armv7l"
            ARCH_MITA="arm"; ARCH_SUDOKU="linux-armv7" ;;
        i386|i686)
            ARCH_SB="linux-386"; ARCH_CF="linux-386"; ARCH_SNELL="linux-i386"
            ARCH_MITA="386"; ARCH_SUDOKU="linux-386" ;;
        *)
            echo -e "\n${RED}不支持的 CPU 架构: $(uname -m)${NC}"
            exit 1 ;;
    esac
}

# ------------------------------------------------------------------------------
# 语义化版本号比对与在线安全自更新机制
# ------------------------------------------------------------------------------
compare_semver() {
    # 输出: gt (远程更新) | eq (版本一致) | lt (本地更新)
    python3 - "$1" "$2" <<'PYEOF'
import re, sys
def parse(v):
    nums = [int(x) for x in re.findall(r"\d+", v)]
    while len(nums) < 3:
        nums.append(0)
    return tuple(nums[:3])
local_v, remote_v = parse(sys.argv[1]), parse(sys.argv[2])
if remote_v > local_v:
    print("gt")
elif remote_v == local_v:
    print("eq")
else:
    print("lt")
PYEOF
}

fetch_remote_nyx_version() {
    if [[ "$REPO_RAW_URL" == *"YOUR_GITHUB_USER"* ]]; then
        echo ""
        return 0
    fi
    curl -fsSL --connect-timeout 6 "$REPO_RAW_URL" 2>/dev/null \
        | grep -m 1 '^NYX_VERSION=' \
        | sed -E 's/^NYX_VERSION="([^"]+)".*/\1/' || true
}

cmd_version() {
    local deployed_ver="未部署"
    [ -f "${CONF_DIR}/version" ] && deployed_ver="v$(tr -d ' \r\n' < "${CONF_DIR}/version")"
    local sb_ver="未安装"
    [ -x "${WORK_DIR}/sing-box" ] && sb_ver=$("${WORK_DIR}/sing-box" version 2>/dev/null | head -n 1 | awk '{print $3}')
    local cf_ver="未安装"
    [ -x "${WORK_DIR}/cloudflared" ] && cf_ver=$("${WORK_DIR}/cloudflared" --version 2>/dev/null | awk '{print $3}')

    echo -e "${CYAN}=== Nyx 版本与组件信息 ===${NC}"
    echo -e "  Nyx 脚本版本   : ${GREEN}v${NYX_VERSION}${NC} (${NYX_CHANNEL} | 构建日期: ${NYX_BUILD_DATE})"
    echo -e "  已部署配置版本 : ${YELLOW}${deployed_ver}${NC}"
    echo -e "  Sing-box 核心  : ${sb_ver:-未知}"
    echo -e "  Cloudflared    : ${cf_ver:-未知}"
    echo -e "  更新源地址     : ${REPO_RAW_URL}"

    if [[ "$REPO_RAW_URL" != *"YOUR_GITHUB_USER"* ]]; then
        local remote_v
        remote_v=$(fetch_remote_nyx_version)
        if [ -n "$remote_v" ]; then
            local cmp
            cmp=$(compare_semver "$NYX_VERSION" "$remote_v" 2>/dev/null || echo "eq")
            if [ "$cmp" = "gt" ]; then
                echo -e "  远端最新版本   : ${GREEN}v${remote_v} (发现新版本！可执行 nyx self-update 升级)${NC}"
            else
                echo -e "  远端最新版本   : ${GREEN}v${remote_v} (已是最新)${NC}"
            fi
        fi
    fi
}

cmd_self_update() {
    echo -e "${CYAN}正在检查 Nyx 脚本更新...${NC}"
    if [[ "$REPO_RAW_URL" == *"YOUR_GITHUB_USER"* ]]; then
        echo -e "${YELLOW}提示：当前脚本中的 REPO_RAW_URL 仍为默认占位地址。${NC}"
        echo -e "请先将 nyx.sh 上传至你的 GitHub 仓库，并将脚本内的 REPO_RAW_URL 修改为你的 Raw 链接。"
        return 1
    fi

    mkdir -p "$WORK_DIR"
    local tmp_script="${WORK_DIR}/nyx_update.tmp.sh"
    if ! curl -fsSL --connect-timeout 10 "$REPO_RAW_URL" -o "$tmp_script"; then
        echo -e "${RED}下载远端脚本失败，请检查网络连接或仓库地址是否正确。${NC}"
        rm -f "$tmp_script"
        return 1
    fi

    local remote_ver
    remote_ver=$(grep -m 1 '^NYX_VERSION=' "$tmp_script" | sed -E 's/^NYX_VERSION="([^"]+)".*/\1/' || true)
    if [ -z "$remote_ver" ]; then
        echo -e "${RED}远端文件内容异常（未检测到 NYX_VERSION 标识），已中止更新。${NC}"
        rm -f "$tmp_script"
        return 1
    fi

    if ! bash -n "$tmp_script" >/dev/null 2>&1; then
        echo -e "${RED}远端脚本语法预检未通过，已拒绝覆盖本地命令以确保安全！${NC}"
        rm -f "$tmp_script"
        return 1
    fi

    local cmp
    cmp=$(compare_semver "$NYX_VERSION" "$remote_ver" 2>/dev/null || echo "eq")
    echo -e "  本地版本: ${YELLOW}v${NYX_VERSION}${NC}  --->  远端版本: ${GREEN}v${remote_ver}${NC}"

    if [ "$cmp" = "eq" ]; then
        local force_upd=""
        prompt_read "当前已是最新版本，是否仍强制覆盖更新? [y/N]: " force_upd
        if [[ ! "${force_upd:-N}" =~ ^[Yy]$ ]]; then
            rm -f "$tmp_script"
            echo -e "${GREEN}已取消覆盖。${NC}"
            return 0
        fi
    fi

    cp -f "$tmp_script" "$BIN_LINK"
    chmod +x "$BIN_LINK"
    rm -f "$tmp_script"
    echo -e "${GREEN}✔ Nyx 已安全更新至 v${remote_ver}！原有配置与密钥均已完整保留。${NC}"
    echo -e "${CYAN}下次直接运行 nyx 即可使用新版本。${NC}"
}

# ------------------------------------------------------------------------------
# 公网 IP 探测
# ------------------------------------------------------------------------------
get_server_ip() {
    local ip=""
    ip=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}')
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ || "$ip" =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|127\.) ]]; then
        ip=$(curl -s4 --connect-timeout 4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | awk -F= '/^ip=/{print $2}' | tr -d '\n\r ')
    fi
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ip=$(curl -s4 --connect-timeout 4 https://ipv4.icanhazip.com 2>/dev/null | tr -d '\n\r ')
    fi
    if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "$ip"
    fi
}

get_server_ipv6() {
    local ip6=""
    ip6=$(curl -s6 --connect-timeout 4 https://api64.ipify.org 2>/dev/null | tr -d '\n\r ')
    [ -z "$ip6" ] && ip6=$(curl -s6 --connect-timeout 4 https://ipv6.icanhazip.com 2>/dev/null | tr -d '\n\r ')
    [ -z "$ip6" ] && ip6=$(ip -6 addr show scope global 2>/dev/null | grep inet6 | awk '{print $2}' | cut -d/ -f1 | head -n 1 | tr -d '\n\r ')
    echo "$ip6"
}

# ------------------------------------------------------------------------------
# 自主设计的 Reality 伪装域名 (SNI) 智能优选与合规体检引擎
# ------------------------------------------------------------------------------
write_sni_scanner() {
    mkdir -p "$WORK_DIR"
    cat > "${WORK_DIR}/sni_scanner.py" <<'EOF'
#!/usr/bin/env python3
import argparse
import concurrent.futures
import ipaddress
import json
import re
import socket
import ssl
import subprocess
import sys
import time

CURATED_DOMAINS = [
    "www.microsoft.com",
    "swdist.apple.com",
    "itunes.apple.com",
    "updates.cdn-apple.com",
    "www.icloud.com",
    "addons.mozilla.org",
    "download-installer.cdn.mozilla.net",
    "www.amazon.com",
    "aws.amazon.com",
    "www.nvidia.com",
    "www.intel.com",
    "www.amd.com",
    "www.oracle.com",
    "www.cisco.com",
    "www.dell.com",
    "www.sony.com",
    "www.samsung.com",
    "www.asus.com",
    "www.logitech.com",
    "www.adobe.com",
    "github.githubassets.com",
    "dl.google.com",
    "www.gstatic.com",
    "cdn.jsdelivr.net",
    "fastly.jsdelivr.net",
    "www.paypal.com",
    "www.yahoo.com",
    "www.ebay.com",
    "www.booking.com",
    "www.bing.com",
]

CF_SIGNATURES = ("cloudflare", "sni.cloudflaressl.com")

def check_x25519_openssl(host, sni, timeout=3.0):
    try:
        cmd = [
            "openssl", "s_client",
            "-connect", f"{host}:443",
            "-servername", sni,
            "-tls1_3",
            "-alpn", "h2",
            "-groups", "X25519"
        ]
        res = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
            text=True,
            errors="ignore"
        )
        out = res.stdout or ""
        if "X25519" in out or ("TLSv1.3" in out and "Cipher is TLS_" in out):
            return True
    except Exception:
        pass
    return False

def parse_der_cert_domains(der_bytes):
    domains = []
    issuer = ""
    try:
        res = subprocess.run(
            ["openssl", "x509", "-inform", "DER", "-noout", "-subject", "-issuer", "-ext", "subjectAltName"],
            input=der_bytes,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=2.0
        )
        text = res.stdout.decode("utf-8", errors="ignore")
        for m in re.finditer(r"DNS:([a-zA-Z0-9.-]+)", text):
            d = m.group(1).strip().lower()
            if d and not d.startswith("*") and "." in d and d not in domains:
                domains.append(d)
        m_cn = re.search(r"CN\s*=\s*([a-zA-Z0-9.-]+)", text)
        if m_cn:
            cn = m_cn.group(1).strip().lower()
            if cn and not cn.startswith("*") and "." in cn and cn not in domains:
                domains.append(cn)
        m_iss = re.search(r"issuer=.*?O\s*=\s*([^,\n/]+)", text, re.IGNORECASE)
        if m_iss:
            issuer = m_iss.group(1).strip().strip('"')
    except Exception:
        pass
    return domains, issuer

def probe_domain(domain, timeout=3.0, verify_x25519=False):
    result = {
        "domain": domain,
        "ip": "",
        "ok": False,
        "tls13": False,
        "h2": False,
        "x25519": False,
        "cert_valid": False,
        "cf_warn": False,
        "issuer": "",
        "rtt_ms": 9999.0,
        "reason": ""
    }
    try:
        t0 = time.perf_counter()
        infos = socket.getaddrinfo(domain, 443, socket.AF_INET, socket.SOCK_STREAM)
        if not infos:
            result["reason"] = "DNS解析失败"
            return result
        target_ip = infos[0][4][0]
        result["ip"] = target_ip

        ctx = ssl.create_default_context()
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.set_alpn_protocols(["h2", "http/1.1"])

        with socket.create_connection((target_ip, 443), timeout=timeout) as raw_sock:
            with ctx.wrap_socket(raw_sock, server_hostname=domain) as ssock:
                rtt = (time.perf_counter() - t0) * 1000.0
                result["rtt_ms"] = round(rtt, 1)
                ver = ssock.version() or ""
                alpn = ssock.selected_alpn_protocol() or ""
                cert = ssock.getpeercert() or {}

                result["tls13"] = (ver == "TLSv1.3")
                result["h2"] = (alpn == "h2")
                result["cert_valid"] = True

                issuer_str = ""
                for item in cert.get("issuer", []):
                    for k, v in item:
                        if k == "organizationName":
                            issuer_str = v
                            break
                result["issuer"] = issuer_str
                low_cert = json.dumps(cert).lower()
                if any(sig in low_cert for sig in CF_SIGNATURES):
                    result["cf_warn"] = True

                if not result["tls13"]:
                    result["reason"] = f"不支持TLS1.3({ver})"
                    return result
                if not result["h2"]:
                    result["reason"] = f"不支持H2({alpn or 'none'})"
                    return result

        if verify_x25519:
            result["x25519"] = check_x25519_openssl(target_ip, domain, timeout=timeout)
            if not result["x25519"]:
                result["reason"] = "未通过X25519检测"
                return result
        else:
            result["x25519"] = True

        result["ok"] = True
        result["reason"] = "通过"
    except ssl.SSLCertVerificationError:
        result["reason"] = "证书校验失败/域名不匹配"
    except ssl.SSLError as e:
        result["reason"] = f"TLS握手失败({str(e)[:28]})"
    except socket.timeout:
        result["reason"] = "连接超时"
    except Exception as e:
        result["reason"] = f"不可达({type(e).__name__})"
    return result

def probe_subnet_ip(ip_str, timeout=1.3):
    try:
        t0 = time.perf_counter()
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.set_alpn_protocols(["h2", "http/1.1"])

        with socket.create_connection((ip_str, 443), timeout=timeout) as raw_sock:
            with ctx.wrap_socket(raw_sock) as ssock:
                rtt = (time.perf_counter() - t0) * 1000.0
                if ssock.version() != "TLSv1.3":
                    return None
                if ssock.selected_alpn_protocol() != "h2":
                    return None
                der = ssock.getpeercert(binary_form=True)
                if not der:
                    return None
                domains, issuer = parse_der_cert_domains(der)
                if not domains:
                    return None
                return {"ip": ip_str, "domains": domains[:3], "issuer": issuer, "rtt_ms": round(rtt, 1)}
    except Exception:
        return None

def run_curated(top_n, out_json):
    print("\033[0;36m正在并发检测 30 个全球优质大站 (TLS1.3 + H2 + 实时握手延迟)...\033[0m", flush=True)
    raw_hits = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=20) as ex:
        futs = [ex.submit(probe_domain, d, 2.5, False) for d in CURATED_DOMAINS]
        for f in concurrent.futures.as_completed(futs):
            r = f.result()
            if r["ok"]:
                raw_hits.append(r)

    raw_hits.sort(key=lambda x: (1 if x["cf_warn"] else 0, x["rtt_ms"]))
    candidates = raw_hits[: max(top_n + 4, 12)]

    print(f"\033[0;36m初筛通过 {len(raw_hits)} 个站点，正在对延迟最优的 Top {len(candidates)} 执行 X25519 深度核验...\033[0m", flush=True)
    verified = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        fut_map = {ex.submit(check_x25519_openssl, c["ip"], c["domain"], 3.0): c for c in candidates}
        for fut, c in fut_map.items():
            if fut.result():
                c["x25519"] = True
                verified.append(c)

    verified.sort(key=lambda x: (1 if x["cf_warn"] else 0, x["rtt_ms"]))
    verified = verified[:top_n]
    print_table(verified, title="全球优质 Reality 伪装域名推荐榜 (按本机实测延迟排序)")
    save_results(out_json, verified)

def run_subnet(server_ip, top_n, out_json):
    try:
        net = ipaddress.ip_network(f"{server_ip}/24", strict=False)
    except Exception:
        print("\033[0;31m无法解析本机 IPv4 网段，请改用全球大站优选模式。\033[0m")
        save_results(out_json, [])
        return

    hosts = [str(ip) for ip in net.hosts() if str(ip) != server_ip]
    print(f"\033[0;36m正在扫描本机同网段 {net} ({len(hosts)} 个邻居 IP 的 443 端口，约需 6~12 秒)...\033[0m", flush=True)

    ip_hits = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=48) as ex:
        futs = [ex.submit(probe_subnet_ip, ip, 1.3) for ip in hosts]
        for f in concurrent.futures.as_completed(futs):
            item = f.result()
            if item:
                ip_hits.append(item)

    if not ip_hits:
        print("\033[1;33m当前 /24 同网段未扫描到开放 TLS1.3+H2 的有效 HTTPS 站点（部分纯净机房属于正常现象）。\033[0m")
        save_results(out_json, [])
        return

    cand_domains = []
    seen = set()
    ip_hits.sort(key=lambda x: x["rtt_ms"])
    for h in ip_hits:
        for d in h["domains"]:
            if d not in seen and not any(bad in d for bad in ("localhost", "example.", ".local", ".internal")):
                seen.add(d)
                cand_domains.append(d)
            if len(cand_domains) >= 24:
                break
        if len(cand_domains) >= 24:
            break

    print(f"\033[0;36m发现 {len(ip_hits)} 个同段 HTTPS 邻居，正在对 {len(cand_domains)} 个候选域名执行完整 Reality 复检...\033[0m", flush=True)
    verified = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
        futs = [ex.submit(probe_domain, d, 2.5, True) for d in cand_domains]
        for f in concurrent.futures.as_completed(futs):
            r = f.result()
            if r["ok"]:
                verified.append(r)

    verified.sort(key=lambda x: (1 if x["cf_warn"] else 0, x["rtt_ms"]))
    verified = verified[:top_n]
    if verified:
        print_table(verified, title=f"同网段 {net} 隐蔽伪装域名优选榜 (同机房极低延迟)")
    else:
        print("\033[1;33m同网段邻居证书未能通过完整域名匹配与 X25519 校验，建议改用【全球大站优选】。\033[0m")
    save_results(out_json, verified)

def run_check(domain, out_json):
    print(f"\033[0;36m正在对自定义域名 [{domain}] 执行 Reality 4重体检 (TLS1.3 / H2 / X25519 / 证书)...\033[0m", flush=True)
    r = probe_domain(domain.strip(), timeout=4.0, verify_x25519=True)
    print("")
    status = "\033[0;32m✔ 合格 (适合作为 Reality 伪装目标)\033[0m" if r["ok"] else f"\033[0;31m✘ 不合格 ({r['reason']})\033[0m"
    print(f"  目标域名 : {r['domain']} ({r['ip'] or '未解析'})")
    print(f"  体检结论 : {status}")
    print(f"  协议特性 : TLS1.3={'✔' if r['tls13'] else '✘'} | ALPN h2={'✔' if r['h2'] else '✘'} | X25519={'✔' if r['x25519'] else '✘'} | 证书校验={'✔' if r['cert_valid'] else '✘'}")
    print(f"  握手延迟 : {r['rtt_ms']} ms | 签发机构: {r['issuer'] or '未知'}")
    if r["cf_warn"]:
        print("  \033[1;33m提示：该域名证书疑似位于 Cloudflare 边缘网络后，Reality 虽可用但更推荐非 CF 独立站点。\033[0m")
    save_results(out_json, [r] if r["ok"] else [])

def print_table(items, title):
    print("")
    print(f"\033[0;36m=== {title} ===\033[0m")
    print(f"{'序号':<4} {'伪装域名 (SNI)':<34} {'延迟(ms)':<10} {'协议栈':<18} {'特征提示'}")
    print("-" * 82)
    for idx, it in enumerate(items, 1):
        tag = "\033[1;33m[CF边缘]\033[0m" if it["cf_warn"] else "\033[0;32m[独立优质]\033[0m"
        proto = "TLS1.3/H2/X25519"
        print(f" {idx:<3} {it['domain']:<34} {str(it['rtt_ms']):<10} {proto:<18} {tag}")
    print("-" * 82)

def save_results(path, items):
    if not path:
        return
    with open(path, "w", encoding="utf-8") as f:
        json.dump(items, f, ensure_ascii=False, indent=2)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["curated", "subnet", "check"], required=True)
    parser.add_argument("--ip", default="")
    parser.add_argument("--domain", default="")
    parser.add_argument("--top", type=int, default=8)
    parser.add_argument("--out", default="")
    args = parser.parse_args()

    if args.mode == "curated":
        run_curated(args.top, args.out)
    elif args.mode == "subnet":
        run_subnet(args.ip, args.top, args.out)
    elif args.mode == "check":
        run_check(args.domain, args.out)

if __name__ == "__main__":
    main()
EOF
    chmod +x "${WORK_DIR}/sni_scanner.py"
}

SELECTED_SNI=""
run_sni_selector() {
    local default_sni="${1:-www.microsoft.com}"
    SELECTED_SNI="$default_sni"
    install_deps
    write_sni_scanner

    local res_json="${WORK_DIR}/sni_results.json"
    local srv_ip
    srv_ip=$(get_server_ip)

    while true; do
        echo -e "\n${CYAN}--- Nyx Reality 伪装域名 (SNI) 智能优选 ---${NC}"
        echo -e "  ${GREEN}1.${NC} 全球高质大站并发体检优选 ${GREEN}(推荐，3秒测出本机最低延迟 TLS1.3+H2+X25519 站点)${NC}"
        echo -e "  ${YELLOW}2.${NC} 本机同网段 /24 隐蔽邻居扫描 ${CYAN}(高阶隐蔽，搜寻同机房独享域名，防撞车)${NC}"
        echo -e "  ${YELLOW}3.${NC} 手动输入自定义域名 (自动执行 4 重合规体检)"
        echo -e "  ${YELLOW}4.${NC} 直接使用默认域名 (${default_sni})"
        local sni_mode=""
        prompt_read "请选择 SNI 获取方式 [1-4] (默认 1): " sni_mode
        sni_mode="${sni_mode:-1}"

        case "$sni_mode" in
            1)
                rm -f "$res_json"
                python3 "${WORK_DIR}/sni_scanner.py" --mode curated --top 8 --out "$res_json"
                ;;
            2)
                if [ -z "$srv_ip" ]; then
                    echo -e "${RED}未检测到本机公网 IPv4，无法扫描 /24 网段，请改选方式 1。${NC}"
                    continue
                fi
                rm -f "$res_json"
                python3 "${WORK_DIR}/sni_scanner.py" --mode subnet --ip "$srv_ip" --top 8 --out "$res_json"
                ;;
            3)
                local custom_dom=""
                prompt_read "请输入要检测的域名 (如 www.apple.com): " custom_dom
                custom_dom=$(echo "$custom_dom" | tr -d ' \r\n')
                [ -z "$custom_dom" ] && continue
                rm -f "$res_json"
                python3 "${WORK_DIR}/sni_scanner.py" --mode check --domain "$custom_dom" --out "$res_json"
                local pass_cnt
                pass_cnt=$(python3 -c "import json; print(len(json.load(open('${res_json}'))))" 2>/dev/null || echo "0")
                if [ "$pass_cnt" -ge 1 ]; then
                    SELECTED_SNI="$custom_dom"
                    echo -e "${GREEN}已选定伪装域名: ${SELECTED_SNI}${NC}"
                    return 0
                else
                    local force_use=""
                    prompt_read "该域名未通过全部体检项，是否仍强制使用? [y/N]: " force_use
                    if [[ "${force_use:-N}" =~ ^[Yy]$ ]]; then
                        SELECTED_SNI="$custom_dom"
                        return 0
                    fi
                    continue
                fi
                ;;
            4)
                SELECTED_SNI="$default_sni"
                echo -e "${GREEN}已使用默认伪装域名: ${SELECTED_SNI}${NC}"
                return 0
                ;;
            *)
                continue
                ;;
        esac

        local total_found
        total_found=$(python3 -c "import json,os; p='${res_json}'; print(len(json.load(open(p))) if os.path.isfile(p) else 0)" 2>/dev/null || echo "0")
        if [ "$total_found" -gt 0 ]; then
            local pick=""
            prompt_read "请输入要选用的域名序号 [1-${total_found}] (默认 1，输入 0 重新扫描): " pick
            pick="${pick:-1}"
            [ "$pick" = "0" ] && continue
            if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "$total_found" ]; then
                SELECTED_SNI=$(python3 -c "import json; print(json.load(open('${res_json}'))[${pick}-1]['domain'])" 2>/dev/null)
                if [ -n "$SELECTED_SNI" ]; then
                    echo -e "${GREEN}已选定伪装域名: ${SELECTED_SNI}${NC}"
                    return 0
                fi
            fi
        else
            echo -e "${YELLOW}本次扫描未获得可用域名，请尝试其他方式或直接选 4 使用默认域名。${NC}"
        fi
    done
}

hot_swap_reality_sni() {
    local new_sni="$1"
    if [ ! -f "${WORK_DIR}/singbox.json" ]; then
        echo -e "${RED}未检测到已部署的 Sing-box 配置，无法热更换。${NC}"
        return 1
    fi

    local old_sni=""
    old_sni=$(python3 - "${WORK_DIR}/singbox.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
for ib in d.get("inbounds", []):
    if ib.get("tag") in ("vless-reality-in", "vless-reality-grpc-in"):
        print(ib.get("tls", {}).get("server_name", ""))
        break
PYEOF
)
    if [ -z "$old_sni" ]; then
        echo -e "${YELLOW}当前部署未启用 VLESS-Reality 协议，无需更换 Reality 伪装域名。${NC}"
        return 0
    fi

    echo -e "${CYAN}正在将 Reality 伪装域名从 [${old_sni}] 无损热更换为 [${new_sni}]...${NC}"
    cp -f "${WORK_DIR}/singbox.json" "${WORK_DIR}/singbox.json.bak"

    python3 - "${WORK_DIR}" "$old_sni" "$new_sni" <<'PYEOF'
import json, os, re, sys

work_dir, old_sni, new_sni = sys.argv[1], sys.argv[2], sys.argv[3]

sb_path = os.path.join(work_dir, "singbox.json")
with open(sb_path, "r", encoding="utf-8") as f:
    sb = json.load(f)

for ib in sb.get("inbounds", []):
    if ib.get("tag") in ("vless-reality-in", "vless-reality-grpc-in"):
        tls = ib.setdefault("tls", {})
        tls["server_name"] = new_sni
        reality = tls.setdefault("reality", {})
        hs = reality.setdefault("handshake", {})
        hs["server"] = new_sni

with open(sb_path, "w", encoding="utf-8") as f:
    json.dump(sb, f, indent=2, ensure_ascii=False)

nodes_path = os.path.join(work_dir, "nodes.txt")
if os.path.isfile(nodes_path):
    with open(nodes_path, "r", encoding="utf-8") as f:
        lines = f.readlines()
    new_lines = []
    for line in lines:
        if "security=reality" in line:
            line = re.sub(r"([?&])sni=[^&#]+", rf"\1sni={new_sni}", line)
        new_lines.append(line)
    with open(nodes_path, "w", encoding="utf-8") as f:
        f.writelines(new_lines)

clash_path = os.path.join(work_dir, "clash.yaml")
if os.path.isfile(clash_path):
    with open(clash_path, "r", encoding="utf-8") as f:
        content = f.read()
    blocks = re.split(r"(?=\n  - name: )", content)
    updated = []
    for blk in blocks:
        if "reality-opts:" in blk:
            blk = re.sub(r"(?m)^(\s*servername:\s*).*$", rf"\1{new_sni}", blk)
        updated.append(blk)
    with open(clash_path, "w", encoding="utf-8") as f:
        f.write("".join(updated))

info_path = os.path.join(work_dir, "info.txt")
if os.path.isfile(info_path):
    with open(info_path, "r", encoding="utf-8") as f:
        info = f.read()
    info = info.replace(f"Reality={old_sni}", f"Reality={new_sni}")
    new_info_lines = []
    for line in info.splitlines(keepends=True):
        if "security=reality" in line:
            line = re.sub(r"([?&])sni=[^&#]+", rf"\1sni={new_sni}", line)
        new_info_lines.append(line)
    with open(info_path, "w", encoding="utf-8") as f:
        f.writelines(new_info_lines)
PYEOF

    if ! "${WORK_DIR}/sing-box" check -c "${WORK_DIR}/singbox.json" >/dev/null 2>&1; then
        echo -e "${RED}新配置校验失败，已自动回滚原配置！${NC}"
        mv -f "${WORK_DIR}/singbox.json.bak" "${WORK_DIR}/singbox.json"
        return 1
    fi
    rm -f "${WORK_DIR}/singbox.json.bak"

    base64 "${WORK_DIR}/nodes.txt" | tr -d '\n' > "${WORK_DIR}/sub.txt"
    local sub_token
    sub_token=$(grep "^SUB_TOKEN=" "${CONF_DIR}/creds.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
    if [ -n "$sub_token" ] && [ -d "${WEB_ROOT}/${sub_token}" ]; then
        cp -f "${WORK_DIR}/nodes.txt" "${WORK_DIR}/sub.txt" "${WORK_DIR}/clash.yaml" "${WEB_ROOT}/${sub_token}/" 2>/dev/null || true
    fi

    has_systemd && systemctl restart nyx-singbox.service >/dev/null 2>&1 || true
    echo -e "${GREEN}✔ Reality 伪装域名已热更换为 [${new_sni}]，Sing-box 已平滑重启，订阅文件已同步！${NC}"
    echo -e "${YELLOW}提示：如需设备同步，请执行 nyx sub-on 开启订阅端口后在客户端点击“更新订阅”。${NC}"
}

cmd_sni_tool() {
    run_sni_selector "www.microsoft.com"
    if [ -f "${WORK_DIR}/singbox.json" ]; then
        local apply_now=""
        prompt_read "是否立即将当前已部署的 Reality 节点热更换为 [${SELECTED_SNI}]? [Y/n] (默认 Y): " apply_now
        if [[ ! "${apply_now:-Y}" =~ ^[Nn]$ ]]; then
            hot_swap_reality_sni "$SELECTED_SNI"
        fi
    else
        echo -e "${CYAN}选定的优质伪装域名为: ${GREEN}${SELECTED_SNI}${NC} (可在运行 nyx install 时使用)"
    fi
}

# ------------------------------------------------------------------------------
# 普通 Linux VPS 常规线路内核网络调优 (BBR + FQ + 自适应缓冲 + MTU黑洞探测)
# ------------------------------------------------------------------------------
optimize_network() {
    local enable_tfo="$1"
    show_progress 12 "正在应用常规 VPS 线路内核调优 (BBR+FQ+自适应缓冲+MTU探测)..."

    modprobe tcp_bbr >/dev/null 2>&1 || true
    ulimit -n 1048576 >/dev/null 2>&1 || true

    local total_mem_mb
    total_mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo "2048")
    local max_buf=33554432
    local def_buf=1048576
    if [[ "$total_mem_mb" -lt 512 ]]; then
        max_buf=8388608
        def_buf=262144
    elif [[ "$total_mem_mb" -lt 1500 ]]; then
        max_buf=16777216
        def_buf=524288
    fi

    local tfo_val=0
    [ "$enable_tfo" = "1" ] && tfo_val=3

    if [ -w /etc ] && [ -w /proc/sys ]; then
        mkdir -p /etc/sysctl.d >/dev/null 2>&1
        cat > "$SYSCTL_CONF" <<EOF
# === Nyx v${NYX_VERSION} Standard Linux VPS Average-Route & 4K Streaming Optimization ===
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = ${tfo_val}

net.core.rmem_default = ${def_buf}
net.core.wmem_default = ${def_buf}
net.core.rmem_max = ${max_buf}
net.core.wmem_max = ${max_buf}
net.ipv4.tcp_rmem = 4096 87380 ${max_buf}
net.ipv4.tcp_wmem = 4096 65536 ${max_buf}

net.ipv4.udp_rmem_min = 16384
net.ipv4.udp_wmem_min = 16384
net.core.netdev_max_backlog = 16384
net.core.somaxconn = 8192
net.ipv4.tcp_max_syn_backlog = 8192

net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
EOF
        sysctl -p "$SYSCTL_CONF" >/dev/null 2>&1 || sysctl --system >/dev/null 2>&1
    fi
}

# ------------------------------------------------------------------------------
# 防火墙与 Hysteria2 端口跳跃管理（全部记录，卸载时 100% 精准回滚）
# ------------------------------------------------------------------------------
open_firewall_port() {
    local port="$1"
    local proto="${2:-both}"
    mkdir -p "$CONF_DIR"
    touch "${CONF_DIR}/opened_ports.list"

    local protos=()
    if [ "$proto" = "both" ]; then protos=("tcp" "udp"); else protos=("$proto"); fi

    for p in "${protos[@]}"; do
        grep -qx "${port}/${p}" "${CONF_DIR}/opened_ports.list" || echo "${port}/${p}" >> "${CONF_DIR}/opened_ports.list"

        if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
            ufw allow "${port}/${p}" >/dev/null 2>&1 || true
        fi
        if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
            firewall-cmd --zone=public --add-port="${port}/${p}" >/dev/null 2>&1 || true
            firewall-cmd --zone=public --permanent --add-port="${port}/${p}" >/dev/null 2>&1 || true
        fi
        if command -v iptables >/dev/null 2>&1; then
            iptables -C INPUT -p "$p" --dport "$port" -j ACCEPT 2>/dev/null || iptables -I INPUT -p "$p" --dport "$port" -j ACCEPT >/dev/null 2>&1 || true
        fi
        if command -v ip6tables >/dev/null 2>&1; then
            ip6tables -C INPUT -p "$p" --dport "$port" -j ACCEPT 2>/dev/null || ip6tables -I INPUT -p "$p" --dport "$port" -j ACCEPT >/dev/null 2>&1 || true
        fi
    done
}

close_firewall_port() {
    local port="$1"
    local p="$2"
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
        ufw delete allow "${port}/${p}" >/dev/null 2>&1 || true
    fi
    if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
        firewall-cmd --zone=public --remove-port="${port}/${p}" >/dev/null 2>&1 || true
        firewall-cmd --zone=public --permanent --remove-port="${port}/${p}" >/dev/null 2>&1 || true
    fi
    if command -v iptables >/dev/null 2>&1; then
        while iptables -C INPUT -p "$p" --dport "$port" -j ACCEPT 2>/dev/null; do
            iptables -D INPUT -p "$p" --dport "$port" -j ACCEPT >/dev/null 2>&1 || break
        done
    fi
    if command -v ip6tables >/dev/null 2>&1; then
        while ip6tables -C INPUT -p "$p" --dport "$port" -j ACCEPT 2>/dev/null; do
            ip6tables -D INPUT -p "$p" --dport "$port" -j ACCEPT >/dev/null 2>&1 || break
        done
    fi
}

setup_hy2_port_hopping() {
    local start_p="$1"
    local end_p="$2"
    local target_p="$3"
    mkdir -p "$CONF_DIR"
    echo "${start_p}:${end_p}:${target_p}" > "${CONF_DIR}/hy2_hop.conf"

    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
        ufw allow "${start_p}:${end_p}/udp" >/dev/null 2>&1 || true
    fi
    if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
        firewall-cmd --zone=public --add-port="${start_p}-${end_p}/udp" >/dev/null 2>&1 || true
        firewall-cmd --zone=public --permanent --add-port="${start_p}-${end_p}/udp" >/dev/null 2>&1 || true
    fi
    if command -v iptables >/dev/null 2>&1; then
        iptables -C INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT >/dev/null 2>&1 || true
        iptables -t nat -C PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" 2>/dev/null || \
            iptables -t nat -A PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" >/dev/null 2>&1 || true
    fi
    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -C INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT 2>/dev/null || ip6tables -I INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT >/dev/null 2>&1 || true
        ip6tables -t nat -C PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" 2>/dev/null || \
            ip6tables -t nat -A PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" >/dev/null 2>&1 || true
    fi

    if has_systemd; then
        cat > "${WORK_DIR}/restore_hop.sh" <<EOF
#!/bin/bash
iptables -C INPUT -p udp --dport ${start_p}:${end_p} -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport ${start_p}:${end_p} -j ACCEPT 2>/dev/null || true
iptables -t nat -C PREROUTING -p udp --dport ${start_p}:${end_p} -j REDIRECT --to-ports ${target_p} 2>/dev/null || iptables -t nat -A PREROUTING -p udp --dport ${start_p}:${end_p} -j REDIRECT --to-ports ${target_p} 2>/dev/null || true
ip6tables -C INPUT -p udp --dport ${start_p}:${end_p} -j ACCEPT 2>/dev/null || ip6tables -I INPUT -p udp --dport ${start_p}:${end_p} -j ACCEPT 2>/dev/null || true
ip6tables -t nat -C PREROUTING -p udp --dport ${start_p}:${end_p} -j REDIRECT --to-ports ${target_p} 2>/dev/null || ip6tables -t nat -A PREROUTING -p udp --dport ${start_p}:${end_p} -j REDIRECT --to-ports ${target_p} 2>/dev/null || true
EOF
        chmod +x "${WORK_DIR}/restore_hop.sh"
        cat > /etc/systemd/system/nyx-hy2-hop.service <<EOF
[Unit]
Description=Nyx Hysteria2 UDP Port Hopping Rules
After=network-online.target

[Service]
Type=oneshot
ExecStart=${WORK_DIR}/restore_hop.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
        systemctl daemon-reload >/dev/null 2>&1
        systemctl enable nyx-hy2-hop.service >/dev/null 2>&1 || true
    fi
}

rollback_hy2_port_hopping() {
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-hy2-hop\.service"; then
        systemctl disable --now nyx-hy2-hop.service >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/nyx-hy2-hop.service
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    if [ -f "${CONF_DIR}/hy2_hop.conf" ]; then
        IFS=':' read -r start_p end_p target_p < "${CONF_DIR}/hy2_hop.conf"
        if [[ "$start_p" =~ ^[0-9]+$ && "$end_p" =~ ^[0-9]+$ && "$target_p" =~ ^[0-9]+$ ]]; then
            if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
                ufw delete allow "${start_p}:${end_p}/udp" >/dev/null 2>&1 || true
            fi
            if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
                firewall-cmd --zone=public --remove-port="${start_p}-${end_p}/udp" >/dev/null 2>&1 || true
                firewall-cmd --zone=public --permanent --remove-port="${start_p}-${end_p}/udp" >/dev/null 2>&1 || true
            fi
            if command -v iptables >/dev/null 2>&1; then
                while iptables -t nat -C PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" 2>/dev/null; do
                    iptables -t nat -D PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" >/dev/null 2>&1 || break
                done
                while iptables -C INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT 2>/dev/null; do
                    iptables -D INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT >/dev/null 2>&1 || break
                done
            fi
            if command -v ip6tables >/dev/null 2>&1; then
                while ip6tables -t nat -C PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" 2>/dev/null; do
                    ip6tables -t nat -D PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" >/dev/null 2>&1 || break
                done
                while ip6tables -C INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT 2>/dev/null; do
                    ip6tables -D INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT >/dev/null 2>&1 || break
                done
            fi
        fi
        rm -f "${CONF_DIR}/hy2_hop.conf" "${WORK_DIR}/restore_hop.sh"
    fi
}

rollback_all_firewall_ports() {
    rollback_hy2_port_hopping
    if [ -f "${CONF_DIR}/opened_ports.list" ]; then
        while IFS='/' read -r port proto; do
            [[ "$port" =~ ^[0-9]+$ ]] && [[ "$proto" =~ ^(tcp|udp)$ ]] && close_firewall_port "$port" "$proto"
        done < "${CONF_DIR}/opened_ports.list"
        rm -f "${CONF_DIR}/opened_ports.list"
    fi
}

# ------------------------------------------------------------------------------
# 离散随机端口分配器 & 凭证持久化管理
# ------------------------------------------------------------------------------
USED_PORTS_IN_RUN=""

is_port_in_use() {
    local port="$1"
    [[ " ${USED_PORTS_IN_RUN} " == *" ${port} "* ]] && return 0
    if command -v ss >/dev/null 2>&1; then
        ss -tuln 2>/dev/null | awk '{print $5}' | grep -qE ":${port}$" && return 0
    fi
    return 1
}

alloc_port() {
    local key="$1"
    local min_p="${2:-15000}"
    local max_p="${3:-58000}"
    mkdir -p "$CONF_DIR"
    local env_file="${CONF_DIR}/ports.env"
    touch "$env_file"

    if [ "${KEEP_CREDS:-1}" = "1" ]; then
        local saved
        saved=$(grep "^${key}=" "$env_file" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
        if [[ "$saved" =~ ^[0-9]+$ ]] && [ "$saved" -ge 1 ] && [ "$saved" -le 65535 ]; then
            if [[ " ${USED_PORTS_IN_RUN} " != *" ${saved} "* ]]; then
                USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} ${saved}"
                echo "$saved"
                return 0
            fi
        fi
    fi

    local p tries=0
    while [ $tries -lt 100 ]; do
        p=$(python3 -c "import random; print(random.randint(${min_p}, ${max_p}))" 2>/dev/null || echo $(( (RANDOM % (max_p - min_p)) + min_p )))
        if ! is_port_in_use "$p"; then
            USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} ${p}"
            grep -v "^${key}=" "$env_file" > "${env_file}.tmp" 2>/dev/null || true
            echo "${key}=${p}" >> "${env_file}.tmp"
            mv -f "${env_file}.tmp" "$env_file"
            echo "$p"
            return 0
        fi
        tries=$((tries+1))
    done
    echo "$((min_p + tries))"
}

load_or_gen_cred() {
    local key="$1"
    local gen_cmd="$2"
    local cred_file="${CONF_DIR}/creds.env"
    mkdir -p "$CONF_DIR"
    touch "$cred_file"
    chmod 600 "$cred_file"

    if [ "${KEEP_CREDS:-1}" = "1" ]; then
        local val
        val=$(grep "^${key}=" "$cred_file" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '\r\n')
        if [ -n "$val" ]; then
            echo "$val"
            return 0
        fi
    fi

    local new_val
    new_val=$(eval "$gen_cmd")
    grep -v "^${key}=" "$cred_file" > "${cred_file}.tmp" 2>/dev/null || true
    echo "${key}=${new_val}" >> "${cred_file}.tmp"
    mv -f "${cred_file}.tmp" "$cred_file"
    chmod 600 "$cred_file"
    echo "$new_val"
}

get_or_create_sub_token() {
    load_or_gen_cred "SUB_TOKEN" "openssl rand -hex 16"
}

# ------------------------------------------------------------------------------
# ACME 正式证书签发 (支持自动续期，失败优雅回退自签证书)
# ------------------------------------------------------------------------------
issue_tls_certificate() {
    local mode="$1"
    local domain="$2"
    local sni_fallback="$3"
    mkdir -p "${WORK_DIR}/cert"

    TLS_IS_OFFICIAL=0
    TLS_SNI="$sni_fallback"

    if [ "$mode" = "acme" ] && [ -n "$domain" ]; then
        show_progress 54 "正在为域名 ${domain} 申请 Let's Encrypt 正式证书..."
        if [ ! -x /root/.acme.sh/acme.sh ]; then
            curl -fsSL https://get.acme.sh | sh -s email="admin@${domain}" >/dev/null 2>&1 || true
        fi
        if [ -x /root/.acme.sh/acme.sh ]; then
            open_firewall_port 80 "tcp"
            /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
            if /root/.acme.sh/acme.sh --issue -d "$domain" --standalone --keylength ec-256 --force >/dev/null 2>&1; then
                /root/.acme.sh/acme.sh --install-cert -d "$domain" --ecc \
                    --key-file "${WORK_DIR}/cert/tls.key" \
                    --fullchain-file "${WORK_DIR}/cert/tls.crt" \
                    --reloadcmd "${BIN_LINK} restart" >/dev/null 2>&1 || true
                if [ -s "${WORK_DIR}/cert/tls.crt" ] && [ -s "${WORK_DIR}/cert/tls.key" ]; then
                    chmod 600 "${WORK_DIR}/cert/tls.key"
                    TLS_IS_OFFICIAL=1
                    TLS_SNI="$domain"
                    return 0
                fi
            fi
            echo -e "\n${YELLOW}警告：域名 ${domain} 申请 ACME 证书失败（请检查解析与 80 端口），已自动回退至自签证书。${NC}"
            sleep 1.5
        fi
    fi

    openssl ecparam -genkey -name prime256v1 -out "${WORK_DIR}/cert/tls.key" >/dev/null 2>&1
    openssl req -new -x509 -days 365 -key "${WORK_DIR}/cert/tls.key" \
        -out "${WORK_DIR}/cert/tls.crt" \
        -subj "/CN=${sni_fallback}" \
        -addext "subjectAltName=DNS:${sni_fallback}" >/dev/null 2>&1
    chmod 600 "${WORK_DIR}/cert/tls.key"
}

# ------------------------------------------------------------------------------
# Systemd 服务托管与安全启停 (统一 nyx-* 服务名)
# ------------------------------------------------------------------------------
create_systemd_service() {
    local name="$1"
    local desc="$2"
    local exec_cmd="$3"
    local after_unit="${4:-network-online.target}"

    if has_systemd; then
        cat > "/etc/systemd/system/${name}.service" <<EOF
[Unit]
Description=${desc}
After=${after_unit}
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${WORK_DIR}
ExecStart=${exec_cmd}
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
        systemctl daemon-reload >/dev/null 2>&1
        systemctl enable --now "${name}.service" >/dev/null 2>&1
    else
        nohup bash -c "${exec_cmd}" > "${WORK_DIR}/${name}.log" 2>&1 &
        echo $! > "${WORK_DIR}/${name}.pid"
    fi
}

stop_all_services() {
    local units=("nyx-singbox" "nyx-argo-router" "nyx-cloudflared" "nyx-snell" "nyx-sudoku" "nyx-sub")
    if has_systemd; then
        for u in "${units[@]}"; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${u}\.service"; then
                systemctl stop "${u}.service" >/dev/null 2>&1 || true
                systemctl disable "${u}.service" >/dev/null 2>&1 || true
                rm -f "/etc/systemd/system/${u}.service"
            fi
        done
        systemctl stop mita >/dev/null 2>&1 || true
        systemctl disable mita >/dev/null 2>&1 || true
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi

    for pf in "${WORK_DIR}"/*.pid; do
        [ -f "$pf" ] || continue
        local pid
        pid=$(tr -d ' \r\n' < "$pf")
        if [[ "$pid" =~ ^[0-9]+$ ]] && [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ]; then
            kill -9 "$pid" >/dev/null 2>&1 || true
        fi
        rm -f "$pf"
    done
}

# ------------------------------------------------------------------------------
# 安全订阅服务 (禁止目录遍历 + 仅允许精确Token路径 + 限时自动关闭)
# ------------------------------------------------------------------------------
write_sub_server_script() {
    cat > "${WORK_DIR}/sub_server.py" <<'EOF'
import argparse
import http.server
import os
import socket
import threading
import time

class DualStackServer(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6
    allow_reuse_address = True

    def server_bind(self):
        try:
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        except Exception:
            pass
        super().server_bind()

def make_handler(root_dir, token):
    allowed = {
        f"/{token}/sub.txt": ("sub.txt", "text/plain; charset=utf-8"),
        f"/{token}/clash.yaml": ("clash.yaml", "text/yaml; charset=utf-8"),
        f"/{token}/surge.conf": ("surge.conf", "text/plain; charset=utf-8"),
        f"/{token}/nodes.txt": ("nodes.txt", "text/plain; charset=utf-8"),
    }

    class StrictSubHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            pass

        def do_GET(self):
            path = self.path.split("?", 1)[0]
            if path not in allowed:
                self.send_response(404)
                self.end_headers()
                return
            fname, ctype = allowed[path]
            fpath = os.path.join(root_dir, token, fname)
            if not os.path.isfile(fpath):
                self.send_response(404)
                self.end_headers()
                return
            with open(fpath, "rb") as f:
                data = f.read()
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

    return StrictSubHandler

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--root", required=True)
    parser.add_argument("--token", required=True)
    parser.add_argument("--timeout", type=int, default=900)
    args = parser.parse_args()

    handler = make_handler(args.root, args.token)
    try:
        server = DualStackServer(("::", args.port), handler)
    except Exception:
        http.server.ThreadingHTTPServer.allow_reuse_address = True
        server = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), handler)

    if args.timeout > 0:
        def auto_stop():
            time.sleep(args.timeout)
            server.shutdown()
        t = threading.Thread(target=auto_stop, daemon=True)
        t.start()

    try:
        server.serve_forever()
    finally:
        server.server_close()

if __name__ == "__main__":
    main()
EOF
}

start_sub_server() {
    local sub_port="$1"
    local sub_token="$2"
    local timeout_sec="$3"

    stop_sub_server >/dev/null 2>&1 || true
    open_firewall_port "$sub_port" "tcp"
    write_sub_server_script

    if has_systemd && [ "$timeout_sec" -eq 0 ]; then
        create_systemd_service "nyx-sub" "Nyx Subscription Server" \
            "/usr/bin/python3 ${WORK_DIR}/sub_server.py --port ${sub_port} --root ${WEB_ROOT} --token ${sub_token} --timeout 0"
    else
        nohup python3 "${WORK_DIR}/sub_server.py" --port "${sub_port}" --root "${WEB_ROOT}" --token "${sub_token}" --timeout "${timeout_sec}" >/dev/null 2>&1 &
        echo $! > "${WORK_DIR}/nyx-sub.pid"
    fi
}

stop_sub_server() {
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-sub\.service"; then
        systemctl stop nyx-sub.service >/dev/null 2>&1 || true
        systemctl disable nyx-sub.service >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/nyx-sub.service
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    if [ -f "${WORK_DIR}/nyx-sub.pid" ]; then
        local pid
        pid=$(tr -d ' \r\n' < "${WORK_DIR}/nyx-sub.pid")
        [[ "$pid" =~ ^[0-9]+$ ]] && kill -9 "$pid" >/dev/null 2>&1 || true
        rm -f "${WORK_DIR}/nyx-sub.pid"
    fi
    if [ -f "${CONF_DIR}/ports.env" ]; then
        local sub_p
        sub_p=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
        [[ "$sub_p" =~ ^[0-9]+$ ]] && close_firewall_port "$sub_p" "tcp"
    fi
}

# ------------------------------------------------------------------------------
# 运维子命令实现
# ------------------------------------------------------------------------------
cmd_status() {
    echo -e "${CYAN}=== Nyx v${NYX_VERSION} 运行状态 ===${NC}"
    if has_systemd; then
        for u in nyx-singbox nyx-argo-router nyx-cloudflared nyx-snell nyx-sudoku nyx-sub nyx-hy2-hop mita; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${u}\.service"; then
                local st
                st=$(systemctl is-active "${u}.service" 2>/dev/null || echo "inactive")
                if [ "$st" = "active" ]; then
                    echo -e "  ${GREEN}●${NC} ${u}.service : ${GREEN}${st}${NC}"
                else
                    echo -e "  ${RED}●${NC} ${u}.service : ${RED}${st}${NC}"
                fi
            fi
        done
    fi
    if [ -f "${WORK_DIR}/nyx-sub.pid" ]; then
        local spid
        spid=$(cat "${WORK_DIR}/nyx-sub.pid" 2>/dev/null)
        if [[ "$spid" =~ ^[0-9]+$ ]] && kill -0 "$spid" 2>/dev/null; then
            echo -e "  ${YELLOW}●${NC} 临时订阅服务 (PID:${spid}) : ${GREEN}运行中 (限时自动关闭)${NC}"
        fi
    fi
    if [ -f "${CONF_DIR}/opened_ports.list" ]; then
        echo -e "\n${CYAN}已放行端口:${NC} $(tr '\n' ' ' < "${CONF_DIR}/opened_ports.list")"
    fi
    if [ -f "${CONF_DIR}/hy2_hop.conf" ]; then
        IFS=':' read -r sp ep tp < "${CONF_DIR}/hy2_hop.conf"
        echo -e "${CYAN}Hy2 端口跳跃:${NC} UDP ${sp}-${ep} -> ${tp}"
    fi
}

cmd_sub_on() {
    local mins="${1:-15}"
    if [ ! -f "${CONF_DIR}/ports.env" ] || [ ! -f "${CONF_DIR}/creds.env" ]; then
        echo -e "${RED}未检测到已部署的配置，请先执行安装。${NC}"
        return 1
    fi
    local sub_port sub_token timeout_sec
    sub_port=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" | tail -n 1 | cut -d= -f2)
    sub_token=$(grep "^SUB_TOKEN=" "${CONF_DIR}/creds.env" | tail -n 1 | cut -d= -f2)
    timeout_sec=$((mins * 60))
    start_sub_server "$sub_port" "$sub_token" "$timeout_sec"
    echo -e "${GREEN}订阅服务已开启！端口: ${sub_port}，将在 ${mins} 分钟后自动关闭。${NC}"
    grep -E "^http://|^clash://|^sub://" "${WORK_DIR}/info.txt" 2>/dev/null || true
}

cmd_sub_off() {
    stop_sub_server
    echo -e "${GREEN}订阅服务已立即停止，且已关闭订阅端口的防火墙放行规则。${NC}"
}

cmd_restart() {
    echo -e "${CYAN}正在重启所有已启用的 Nyx 服务...${NC}"
    if has_systemd; then
        for u in nyx-singbox nyx-argo-router nyx-cloudflared nyx-snell nyx-sudoku mita; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${u}\.service"; then
                systemctl restart "${u}.service" >/dev/null 2>&1 && echo -e "  ${GREEN}✓${NC} 已重启 ${u}"
            fi
        done
    else
        echo -e "${YELLOW}当前系统不支持 systemd，请执行 nyx install 重新拉起。${NC}"
    fi
}

cmd_update_core() {
    detect_arch
    echo -e "${CYAN}正在检查并更新已安装的核心组件...${NC}"
    if [ -x "${WORK_DIR}/sing-box" ]; then
        local sb_tag sb_ver
        sb_tag=$(get_github_latest_tag "SagerNet/sing-box" "v1.12.12")
        sb_ver="${sb_tag#v}"
        echo -e "  正在更新 Sing-box 至 v${sb_ver}..."
        has_systemd && systemctl stop nyx-singbox.service >/dev/null 2>&1 || true
        curl -fsSL "https://github.com/SagerNet/sing-box/releases/download/v${sb_ver}/sing-box-${sb_ver}-${ARCH_SB}.tar.gz" -o "${WORK_DIR}/sb.tar.gz" && \
        tar -xzf "${WORK_DIR}/sb.tar.gz" -C "${WORK_DIR}" >/dev/null 2>&1 && \
        mv -f "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}/sing-box" "${WORK_DIR}/sing-box" && \
        chmod +x "${WORK_DIR}/sing-box"
        rm -rf "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}" "${WORK_DIR}/sb.tar.gz"
        has_systemd && systemctl start nyx-singbox.service >/dev/null 2>&1 || true
        echo -e "  ${GREEN}✓ Sing-box 更新完成：$(${WORK_DIR}/sing-box version 2>/dev/null | head -n 1)${NC}"
    fi
    if [ -x "${WORK_DIR}/cloudflared" ]; then
        echo -e "  正在更新 Cloudflared..."
        has_systemd && systemctl stop nyx-cloudflared.service >/dev/null 2>&1 || true
        curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-${ARCH_CF}" -o "${WORK_DIR}/cloudflared" && \
        chmod +x "${WORK_DIR}/cloudflared"
        has_systemd && systemctl start nyx-cloudflared.service >/dev/null 2>&1 || true
        echo -e "  ${GREEN}✓ Cloudflared 更新完成${NC}"
    fi
}

cmd_switch_outbound() {
    if [ ! -f "${WORK_DIR}/singbox.json" ]; then
        echo -e "${RED}未检测到 Sing-box 配置文件。${NC}"
        return 1
    fi
    echo -e "${CYAN}=== 切换 Sing-box 出站 IP 优先级 ===${NC}"
    echo -e "  1. prefer_ipv4 (IPv4 优先，常规推荐)"
    echo -e "  2. prefer_ipv6 (IPv6 优先，部分机器可改善 Google/流媒体风控)"
    echo -e "  3. ipv4_only   (强制仅走 IPv4 出站)"
    local ch=""
    prompt_read "请选择 [1-3]: " ch
    local strat="prefer_ipv4"
    case "$ch" in
        2) strat="prefer_ipv6" ;;
        3) strat="ipv4_only" ;;
        *) strat="prefer_ipv4" ;;
    esac
    cp -f "${WORK_DIR}/singbox.json" "${WORK_DIR}/singbox.json.bak"
    python3 - "${WORK_DIR}/singbox.json" "$strat" <<'PYEOF'
import json, sys
p, s = sys.argv[1], sys.argv[2]
with open(p, "r", encoding="utf-8") as f:
    d = json.load(f)
dns = d.setdefault("dns", {})
servers = dns.setdefault("servers", [])
if not any(isinstance(sv, dict) and sv.get("tag") == "local" for sv in servers):
    servers.append({"type": "local", "tag": "local"})
d.setdefault("route", {})["default_domain_resolver"] = "local"
for ob in d.get("outbounds", []):
    if ob.get("tag") == "direct":
        ob.pop("domain_strategy", None)
        ob["domain_resolver"] = {"server": "local", "strategy": s}
with open(p, "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2, ensure_ascii=False)
PYEOF
    if ! "${WORK_DIR}/sing-box" check -c "${WORK_DIR}/singbox.json" >/dev/null 2>&1; then
        echo -e "${RED}配置校验失败，已自动回滚原配置！${NC}"
        mv -f "${WORK_DIR}/singbox.json.bak" "${WORK_DIR}/singbox.json"
        return 1
    fi
    rm -f "${WORK_DIR}/singbox.json.bak"
    cmd_restart
    echo -e "${GREEN}出站优先级已切换为: ${strat}${NC}"
}

cmd_uninstall() {
    echo -e "${YELLOW}开始彻底卸载 Nyx...${NC}"
    stop_all_services
    stop_sub_server
    rollback_all_firewall_ports

    if command -v dpkg >/dev/null 2>&1 && dpkg -s mita >/dev/null 2>&1; then
        dpkg -r mita >/dev/null 2>&1 || true
    fi

    rm -rf "$WORK_DIR" "$CONF_DIR" "$WEB_ROOT" "$SYSCTL_CONF" /etc/mita /var/run/mita /var/cache/mita "$BIN_LINK"
    sysctl --system >/dev/null 2>&1 || true
    echo -e "${GREEN}卸载完成！所有 Nyx 代理服务、端口跳跃、防火墙规则、内核调优与配置文件已无痕清理。${NC}"
    exit 0
}

# ------------------------------------------------------------------------------
# 协议解析函数（支持方案 A/B/C 或数字编号 "1 2 3"）
# ------------------------------------------------------------------------------
P_REALITY_VISION=0; P_HY2=0; P_ARGO=0; P_TUIC=0; P_ANYTLS=0
P_REALITY_GRPC=0; P_SNELL=0; P_MIERU=0; P_SUDOKU=0; P_SS=0

apply_protocol_selection() {
    local sel="$1"
    local upper
    upper=$(echo "$sel" | tr '[:lower:]' '[:upper:]' | tr ',' ' ')
    local cnt=0
    case "$upper" in
        A) P_REALITY_VISION=1; P_HY2=1; P_ARGO=1; cnt=3 ;;
        B) P_REALITY_VISION=1; P_HY2=1; P_TUIC=1; cnt=3 ;;
        C) P_REALITY_VISION=1; P_ANYTLS=1; P_HY2=1; P_MIERU=1; P_ARGO=1; cnt=5 ;;
        *)
            for c in $upper; do
                case "$c" in
                    1) P_REALITY_VISION=1; cnt=$((cnt+1)) ;;
                    2) P_HY2=1; cnt=$((cnt+1)) ;;
                    3) P_ARGO=1; cnt=$((cnt+1)) ;;
                    4) P_TUIC=1; cnt=$((cnt+1)) ;;
                    5) P_ANYTLS=1; cnt=$((cnt+1)) ;;
                    6) P_REALITY_GRPC=1; cnt=$((cnt+1)) ;;
                    7) P_SNELL=1; cnt=$((cnt+1)) ;;
                    8) P_MIERU=1; cnt=$((cnt+1)) ;;
                    9) P_SUDOKU=1; cnt=$((cnt+1)) ;;
                    10) P_SS=1; cnt=$((cnt+1)) ;;
                esac
            done
            ;;
    esac
    return $([ $cnt -gt 0 ] && echo 0 || echo 1)
}

# ------------------------------------------------------------------------------
# 交互式部署向导（支持 AUTO_MODE=1 全自动无交互，支持 SNI="auto" 自动优选）
# ------------------------------------------------------------------------------
interactive_wizard() {
    if [ "$AUTO_MODE" = "1" ] || [ -n "$PROTOCOLS" ]; then
        VPS_MODE="${VPS_MODE:-1}"
        PROTOCOLS="${PROTOCOLS:-A}"
        apply_protocol_selection "$PROTOCOLS" || { P_REALITY_VISION=1; P_HY2=1; P_ARGO=1; }
        CERT_MODE="${CERT_MODE:-self}"
        if [ "${REALITY_SNI:-}" = "auto" ]; then
            install_deps
            write_sni_scanner
            python3 "${WORK_DIR}/sni_scanner.py" --mode curated --top 3 --out "${WORK_DIR}/sni_results.json" >/dev/null 2>&1 || true
            local best_sni
            best_sni=$(python3 -c "import json; d=json.load(open('${WORK_DIR}/sni_results.json')); print(d[0]['domain'] if d else '')" 2>/dev/null || echo "")
            REALITY_SNI="${best_sni:-www.microsoft.com}"
        else
            REALITY_SNI="${REALITY_SNI:-www.microsoft.com}"
        fi
        ENABLE_TFO="${ENABLE_TFO:-0}"
        OUTBOUND_STRATEGY="${OUTBOUND_STRATEGY:-prefer_ipv4}"
        SUB_TIMEOUT="${SUB_TIMEOUT:-900}"
        KEEP_CREDS="${KEEP_CREDS:-1}"
        HY2_HOP_RANGE="${HY2_HOP_RANGE:-none}"
        return 0
    fi

    clear
    print_banner

    if [ -f "${CONF_DIR}/creds.env" ]; then
        local keep_in=""
        prompt_read "检测到历史 Nyx 配置，是否保留原端口与密钥(免重复导入客户端)? [Y/n] (默认 Y): " keep_in
        [[ "${keep_in:-Y}" =~ ^[Nn]$ ]] && KEEP_CREDS="0" || KEEP_CREDS="1"
    else
        KEEP_CREDS="1"
    fi

    # 1. 服务器网络类型
    echo -e "\n${BOLD}[步骤 1/5] 服务器网络类型：${NC}"
    echo -e "  ${YELLOW}1.${NC} 独立公网 IP VPS ${GREEN}(默认，常规 VPS 选此项)${NC}"
    echo -e "  ${YELLOW}2.${NC} NAT VPS (仅保留 Argo + IPv6 节点，不空跑多余直连进程)"
    local mode_in=""
    prompt_read "请选择 [1-2] (默认 1): " mode_in
    VPS_MODE="${mode_in:-1}"

    if [ "$VPS_MODE" = "2" ]; then
        while true; do
            local nat_p=""
            prompt_read "请输入 NAT VPS 可用端口用于临时获取订阅 (1-65535): " nat_p
            if [[ "$nat_p" =~ ^[0-9]+$ ]] && [ "$nat_p" -ge 1 ] && [ "$nat_p" -le 65535 ]; then
                NAT_SUB_PORT="$nat_p"
                break
            fi
            echo -e "${RED}端口无效，请重新输入。${NC}"
        done
    fi

    # 2. 协议选择
    echo -e "\n${BOLD}[步骤 2/5] 请选择要安装的协议组合：${NC}"
    echo -e "  ${GREEN}A.${NC} ${BOLD}常规线路黄金组合 (强烈推荐)${NC}"
    echo -e "     └─ VLESS-Reality-Vision + Hysteria2 + Argo双路径(ECH+优选)"
    echo -e "  ${GREEN}B.${NC} ${BOLD}极简纯直连组合 (单核心零负担)${NC}"
    echo -e "     └─ VLESS-Reality-Vision + Hysteria2 + TUIC v5"
    echo -e "  ${GREEN}C.${NC} ${BOLD}强抗封锁组合${NC}"
    echo -e "     └─ VLESS-Reality-Vision + AnyTLS + Hysteria2 + Mieru + Argo"
    echo -e "  ${YELLOW}D.${NC} ${BOLD}自定义逐项多选${NC} (从 10 种协议中自由勾选)"
    local preset=""
    prompt_read "请选择方案 [A/B/C/D] (默认 A): " preset
    preset=$(echo "${preset:-A}" | tr '[:lower:]' '[:upper:]')

    if [ "$preset" = "D" ]; then
        echo -e "\n${CYAN}--- 可选协议清单 (输入序号，用空格分隔，例如: 1 2 3 7) ---${NC}"
        echo -e "  ${YELLOW}1.${NC} VLESS-Reality-Vision  (TCP 主力抗封锁，免证书，最推荐)"
        echo -e "  ${YELLOW}2.${NC} Hysteria2             (QUIC/UDP，一般线路晚高峰/4K 提速利器)"
        echo -e "  ${YELLOW}3.${NC} Argo 隧道双路径       (VLESS-WS + Trojan-WS，支持固定Token或临时隧道)"
        echo -e "  ${YELLOW}4.${NC} TUIC v5               (QUIC + BBR + 0-RTT，低延迟 UDP/游戏)"
        echo -e "  ${YELLOW}5.${NC} AnyTLS                (动态 Padding 抗特征 TCP 协议)"
        echo -e "  ${YELLOW}6.${NC} VLESS-Reality-gRPC    (Reality 多路复用模式)"
        echo -e "  ${YELLOW}7.${NC} Snell v4 双栈         (独立进程，Surge / Clash Verge / Mihomo 专属)"
        echo -e "  ${YELLOW}8.${NC} Mieru (TCP)           (独立进程，高隐蔽强抗 DPI 协议)"
        echo -e "  ${YELLOW}9.${NC} Sudoku                (独立进程，AEAD + 动态填充，Mihomo 原生)"
        echo -e " ${YELLOW}10.${NC} Shadowsocks           (轻量级原生加密，IPv6/双栈备用)"
        while true; do
            local choices=""
            prompt_read "请输入要安装的协议编号 (空格分隔，默认 1 2 3): " choices
            choices="${choices:-1 2 3}"
            if apply_protocol_selection "$choices"; then break; fi
            echo -e "${RED}未识别到有效编号，请重新输入！${NC}"
        done
    else
        apply_protocol_selection "$preset" || apply_protocol_selection "A"
    fi

    # 3. 证书模式 & 智能伪装域名优选
    echo -e "\n${BOLD}[步骤 3/5] 证书与伪装域名配置：${NC}"
    CERT_MODE="self"
    if [ $((P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ]; then
        echo -e "  ${GREEN}1.${NC} 零配置自签名证书 (无需域名，直接可用)"
        echo -e "  ${YELLOW}2.${NC} 自有域名申请 ACME 正式证书 (需域名已解析到本机且 80 端口空闲，免跳过验证)"
        local cm_in=""
        prompt_read "请选择 Hysteria2/TUIC/AnyTLS 证书模式 [1-2] (默认 1): " cm_in
        if [ "${cm_in:-1}" = "2" ]; then
            local dom_in=""
            prompt_read "请输入已解析到本 VPS 的域名 (例如 node.example.com): " dom_in
            if [ -n "$dom_in" ]; then
                CERT_MODE="acme"
                ACME_DOMAIN="$dom_in"
            fi
        fi
    fi

    if [ $((P_REALITY_VISION + P_REALITY_GRPC + P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ]; then
        run_sni_selector "www.microsoft.com"
        REALITY_SNI="$SELECTED_SNI"
    else
        REALITY_SNI="www.microsoft.com"
    fi

    # 4. Argo 固定/临时模式 & Hy2 端口跳跃
    echo -e "\n${BOLD}[步骤 4/5] 高级抗封锁与线路加速选项：${NC}"
    if [ $P_ARGO -eq 1 ]; then
        echo -e "  ${CYAN}Argo 隧道模式：直接回车使用临时隧道；如需永久固定域名，请输入 Cloudflare Zero Trust Token${NC}"
        local tk_in="" dm_in=""
        prompt_read "Cloudflare Argo 固定隧道 Token (留空则用临时隧道): " tk_in
        if [ -n "$tk_in" ]; then
            prompt_read "请输入在 CF 后台绑定的固定隧道域名 (如 argo.example.com): " dm_in
            if [ -n "$dm_in" ]; then
                ARGO_TOKEN="$tk_in"
                ARGO_DOMAIN="$dm_in"
            fi
        fi
    fi

    HY2_HOP_RANGE="none"
    if [ $P_HY2 -eq 1 ] && [ "$VPS_MODE" = "1" ]; then
        local hop_in=""
        prompt_read "是否为 Hysteria2 开启 UDP 端口跳跃 (常规线路防运营商 UDP 限速)? [y/N] (默认 N): " hop_in
        if [[ "${hop_in:-N}" =~ ^[Yy]$ ]]; then
            local range_in=""
            prompt_read "请输入跳跃端口范围 (格式 起始-结束，默认 32000-32050): " range_in
            HY2_HOP_RANGE="${range_in:-32000-32050}"
        fi
    fi

    local tfo_in=""
    prompt_read "是否开启 TCP Fast Open (TFO)? 部分国内家宽易丢包 [y/N] (默认 N): " tfo_in
    [[ "${tfo_in:-N}" =~ ^[Yy]$ ]] && ENABLE_TFO="1" || ENABLE_TFO="0"

    echo -e "  出站 IP 优先级：1. IPv4优先(默认)  2. IPv6优先  3. 仅IPv4"
    local ob_in=""
    prompt_read "请选择出站优先级 [1-3] (默认 1): " ob_in
    case "${ob_in:-1}" in
        2) OUTBOUND_STRATEGY="prefer_ipv6" ;;
        3) OUTBOUND_STRATEGY="ipv4_only" ;;
        *) OUTBOUND_STRATEGY="prefer_ipv4" ;;
    esac

    # 5. 订阅服务安全策略
    echo -e "\n${BOLD}[步骤 5/5] 订阅链接托管安全策略：${NC}"
    echo -e "  ${GREEN}1.${NC} 临时开放 15 分钟后自动关闭并封堵端口 ${GREEN}(推荐，安全防暴露)${NC}"
    echo -e "  ${YELLOW}2.${NC} 长期常驻运行 (含 32 位随机路径，随时可拉取更新)"
    local sub_mode=""
    prompt_read "请选择 [1-2] (默认 1): " sub_mode
    [ "${sub_mode:-1}" = "2" ] && SUB_TIMEOUT="0" || SUB_TIMEOUT="900"
}

# ------------------------------------------------------------------------------
# 核心部署流程
# ------------------------------------------------------------------------------
deploy_all() {
    interactive_wizard

    clear
    print_banner
    echo -e "${GREEN}${BOLD}  正在按需部署所选协议模块...${NC}\n"

    show_progress 3 "正在清理旧服务与防火墙记录..."
    stop_all_services
    stop_sub_server
    rollback_all_firewall_ports

    install_deps
    optimize_network "$ENABLE_TFO"
    detect_arch
    write_sni_scanner

    mkdir -p "${WORK_DIR}/cert" "${CONF_DIR}" "${WEB_ROOT}"
    echo "$NYX_VERSION" > "${CONF_DIR}/version"
    cd "$WORK_DIR" || exit 1

    # 探测公网 IP
    show_progress 18 "正在探测服务器双栈公网 IP..."
    local server_ip server_ipv6
    server_ip=$(get_server_ip)
    server_ipv6=$(get_server_ipv6)

    local direct_host="" direct_yaml_host=""
    if [ "$VPS_MODE" = "2" ]; then
        if [ -n "$server_ipv6" ]; then
            direct_host="[${server_ipv6}]"
            direct_yaml_host="$server_ipv6"
        else
            echo -e "\n${YELLOW}提示：NAT 模式下未检测到公网 IPv6，已自动关闭直连协议，仅部署 Argo 隧道。${NC}"
            P_REALITY_VISION=0; P_HY2=0; P_TUIC=0; P_ANYTLS=0; P_REALITY_GRPC=0
            P_SNELL=0; P_MIERU=0; P_SUDOKU=0; P_SS=0; P_ARGO=1
        fi
    else
        if [ -n "$server_ip" ]; then
            direct_host="$server_ip"
            direct_yaml_host="$server_ip"
        elif [ -n "$server_ipv6" ]; then
            direct_host="[${server_ipv6}]"
            direct_yaml_host="$server_ipv6"
        fi
    fi

    local need_singbox=0 need_cert=0
    [ $((P_REALITY_VISION + P_HY2 + P_ARGO + P_TUIC + P_ANYTLS + P_REALITY_GRPC + P_SS)) -gt 0 ] && need_singbox=1
    [ $((P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ] && need_cert=1

    # 1. 按需下载核心二进制
    if [ $need_singbox -eq 1 ]; then
        show_progress 25 "正在获取并下载官方 Sing-box 稳定版核心..."
        local sb_tag sb_ver
        sb_tag=$(get_github_latest_tag "SagerNet/sing-box" "v1.12.12")
        sb_ver="${sb_tag#v}"
        curl -fsSL "https://github.com/SagerNet/sing-box/releases/download/v${sb_ver}/sing-box-${sb_ver}-${ARCH_SB}.tar.gz" -o sb.tar.gz
        tar -xzf sb.tar.gz >/dev/null 2>&1
        mv -f "sing-box-${sb_ver}-${ARCH_SB}/sing-box" "${WORK_DIR}/sing-box"
        chmod +x "${WORK_DIR}/sing-box"
        rm -rf "sing-box-${sb_ver}-${ARCH_SB}" sb.tar.gz
        [ ! -x "${WORK_DIR}/sing-box" ] && { echo -e "\n${RED}Sing-box 下载失败，请检查服务器 GitHub 连通性。${NC}"; exit 1; }
    fi

    if [ $P_ARGO -eq 1 ]; then
        show_progress 34 "正在下载 Cloudflare Argo 组件 (cloudflared)..."
        curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-${ARCH_CF}" -o "${WORK_DIR}/cloudflared"
        chmod +x "${WORK_DIR}/cloudflared"
        [ ! -x "${WORK_DIR}/cloudflared" ] && { echo -e "\n${RED}cloudflared 下载失败！${NC}"; exit 1; }
    fi

    if [ $P_SNELL -eq 1 ]; then
        show_progress 40 "正在下载官方 Snell v4 服务端..."
        curl -fsSL "https://dl.nssurge.com/snell/snell-server-v4.1.1-${ARCH_SNELL}.zip" -o snell.zip || true
        if [ -s snell.zip ] && unzip -t snell.zip >/dev/null 2>&1; then
            unzip -oq snell.zip -d "${WORK_DIR}/" >/dev/null 2>&1
            chmod +x "${WORK_DIR}/snell-server" 2>/dev/null || true
        fi
        rm -f snell.zip
    fi

    local mita_bin="" mita_systemd=0
    if [ $P_MIERU -eq 1 ]; then
        show_progress 45 "正在下载官方 Mieru (mita) 服务端..."
        local mita_tag mita_ver mita_deb_url
        mita_tag=$(get_github_latest_tag "enfein/mieru" "")
        mita_ver="${mita_tag#v}"
        if [ -n "$mita_ver" ]; then
            mita_deb_url="https://github.com/enfein/mieru/releases/download/${mita_tag}/mita_${mita_ver}_${ARCH_MITA}.deb"
        else
            mita_deb_url=$(curl -s "https://api.github.com/repos/enfein/mieru/releases/latest" \
                | grep -oE "https://github\.com/enfein/mieru/releases/download/[^\"]*mita_[^\"]*_${ARCH_MITA}\.deb" | head -n 1 || true)
        fi
        if [ -n "$mita_deb_url" ]; then
            mkdir -p "${WORK_DIR}/tmp_mita"
            curl -fsSL "$mita_deb_url" -o "${WORK_DIR}/tmp_mita/mita.deb" || true
            if [ -s "${WORK_DIR}/tmp_mita/mita.deb" ]; then
                if command -v dpkg >/dev/null 2>&1 && has_systemd; then
                    dpkg -i "${WORK_DIR}/tmp_mita/mita.deb" >/dev/null 2>&1 || true
                    if command -v mita >/dev/null 2>&1; then
                        mita_bin=$(command -v mita); mita_systemd=1
                    fi
                fi
                if [ -z "$mita_bin" ]; then
                    if command -v dpkg-deb >/dev/null 2>&1; then
                        dpkg-deb -x "${WORK_DIR}/tmp_mita/mita.deb" "${WORK_DIR}/tmp_mita/extract" >/dev/null 2>&1
                    elif command -v ar >/dev/null 2>&1; then
                        (cd "${WORK_DIR}/tmp_mita" && ar x mita.deb && mkdir -p extract && tar -xf data.tar.* -C extract) >/dev/null 2>&1
                    fi
                    local mbin
                    mbin=$(find "${WORK_DIR}/tmp_mita/extract" -type f -name "mita" 2>/dev/null | head -n 1)
                    [ -n "$mbin" ] && { mv -f "$mbin" "${WORK_DIR}/mita"; chmod +x "${WORK_DIR}/mita"; mita_bin="${WORK_DIR}/mita"; }
                fi
            fi
            rm -rf "${WORK_DIR}/tmp_mita"
        fi
    fi

    if [ $P_SUDOKU -eq 1 ]; then
        show_progress 50 "正在下载 Sudoku 服务端..."
        local sudoku_url
        sudoku_url=$(curl -s "https://api.github.com/repos/SUDOKU-ASCII/sudoku/releases/latest" \
            | grep -oE "https://github\.com/SUDOKU-ASCII/sudoku/releases/download/[^\"]*${ARCH_SUDOKU}[^\"]*" | head -n 1 || true)
        if [ -n "$sudoku_url" ]; then
            mkdir -p "${WORK_DIR}/tmp_sudoku"
            if [[ "$sudoku_url" == *.tar.gz ]]; then
                curl -fsSL "$sudoku_url" -o "${WORK_DIR}/tmp_sudoku/s.tar.gz" || true
                tar -xzf "${WORK_DIR}/tmp_sudoku/s.tar.gz" -C "${WORK_DIR}/tmp_sudoku" >/dev/null 2>&1 || true
            elif [[ "$sudoku_url" == *.zip ]]; then
                curl -fsSL "$sudoku_url" -o "${WORK_DIR}/tmp_sudoku/s.zip" || true
                unzip -oq "${WORK_DIR}/tmp_sudoku/s.zip" -d "${WORK_DIR}/tmp_sudoku" >/dev/null 2>&1 || true
            else
                curl -fsSL "$sudoku_url" -o "${WORK_DIR}/tmp_sudoku/sudoku" || true
            fi
            local sbin
            sbin=$(find "${WORK_DIR}/tmp_sudoku" -type f -name "*sudoku*" ! -name "*.tar.gz" ! -name "*.zip" 2>/dev/null | head -n 1)
            [ -n "$sbin" ] && { mv -f "$sbin" "${WORK_DIR}/sudoku"; chmod +x "${WORK_DIR}/sudoku"; }
            rm -rf "${WORK_DIR}/tmp_sudoku"
        fi
    fi

    # 2. 证书与独立凭证
    TLS_IS_OFFICIAL=0
    TLS_SNI="$REALITY_SNI"
    if [ $need_cert -eq 1 ]; then
        issue_tls_certificate "$CERT_MODE" "$ACME_DOMAIN" "$REALITY_SNI"
    fi

    show_progress 58 "正在加载或生成独立协议密钥与离散端口..."
    local reality_priv="" reality_pub="" reality_sid=""
    if [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ]; then
        if [ "${KEEP_CREDS:-1}" = "1" ] && grep -q "^REALITY_PRIV=" "${CONF_DIR}/creds.env" 2>/dev/null; then
            reality_priv=$(grep "^REALITY_PRIV=" "${CONF_DIR}/creds.env" | tail -n 1 | cut -d= -f2-)
            reality_pub=$(grep "^REALITY_PUB=" "${CONF_DIR}/creds.env" | tail -n 1 | cut -d= -f2-)
        else
            local rkeys
            rkeys=$("${WORK_DIR}/sing-box" generate reality-keypair)
            reality_priv=$(echo "$rkeys" | awk '/PrivateKey:/ {print $2}')
            reality_pub=$(echo "$rkeys" | awk '/PublicKey:/ {print $2}')
            load_or_gen_cred "REALITY_PRIV" "echo '${reality_priv}'" >/dev/null
            load_or_gen_cred "REALITY_PUB" "echo '${reality_pub}'" >/dev/null
        fi
        reality_sid=$(load_or_gen_cred "REALITY_SID" "openssl rand -hex 8")
    fi

    local uuid_argo_vl uuid_argo_tr uuid_rel_v uuid_rel_g uuid_tuic
    uuid_argo_vl=$(load_or_gen_cred "UUID_ARGO_VL" "cat /proc/sys/kernel/random/uuid")
    uuid_argo_tr=$(load_or_gen_cred "UUID_ARGO_TR" "openssl rand -hex 16")
    uuid_rel_v=$(load_or_gen_cred "UUID_REL_V" "cat /proc/sys/kernel/random/uuid")
    uuid_rel_g=$(load_or_gen_cred "UUID_REL_G" "cat /proc/sys/kernel/random/uuid")
    uuid_tuic=$(load_or_gen_cred "UUID_TUIC" "cat /proc/sys/kernel/random/uuid")

    local pass_hy2 pass_tuic pass_anytls pass_ss pass_snell pass_mieru pass_sudoku
    pass_hy2=$(load_or_gen_cred "PASS_HY2" "openssl rand -hex 14")
    pass_tuic=$(load_or_gen_cred "PASS_TUIC" "openssl rand -hex 14")
    pass_anytls=$(load_or_gen_cred "PASS_ANYTLS" "openssl rand -hex 14")
    pass_ss=$(load_or_gen_cred "PASS_SS" "openssl rand -hex 14")
    pass_snell=$(load_or_gen_cred "PASS_SNELL" "openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 24")
    pass_mieru=$(load_or_gen_cred "PASS_MIERU" "openssl rand -hex 14")
    pass_sudoku=$(load_or_gen_cred "PASS_SUDOKU" "openssl rand -hex 14")

    local urlpath_vl urlpath_tr grpc_service mieru_user ss_method
    urlpath_vl=$(load_or_gen_cred "PATH_VL" "echo vl-\$(openssl rand -hex 5)")
    urlpath_tr=$(load_or_gen_cred "PATH_TR" "echo tr-\$(openssl rand -hex 5)")
    grpc_service=$(load_or_gen_cred "GRPC_SVC" "echo gr-\$(openssl rand -hex 5)")
    mieru_user=$(load_or_gen_cred "MIERU_USER" "echo mu_\$(openssl rand -hex 4)")
    ss_method="aes-128-gcm"

    # 离散分配端口并精确放行
    local p_argo_entry=0 p_argo_vl=0 p_argo_tr=0
    local p_rel_v=0 p_rel_g=0 p_hy2=0 p_tuic=0 p_anytls=0 p_ss=0 p_snell=0 p_mieru=0 p_sudoku=0

    if [ $P_ARGO -eq 1 ]; then
        p_argo_entry=$(alloc_port "ARGO_ENTRY" 11000 14900)
        p_argo_vl=$(alloc_port "ARGO_VL" 11000 14900)
        p_argo_tr=$(alloc_port "ARGO_TR" 11000 14900)
    fi
    if [ $P_REALITY_VISION -eq 1 ]; then p_rel_v=$(alloc_port "REALITY_VISION" 15000 58000); open_firewall_port "$p_rel_v" "tcp"; fi
    if [ $P_REALITY_GRPC -eq 1 ]; then p_rel_g=$(alloc_port "REALITY_GRPC" 15000 58000); open_firewall_port "$p_rel_g" "tcp"; fi
    if [ $P_HY2 -eq 1 ]; then p_hy2=$(alloc_port "HYSTERIA2" 15000 58000); open_firewall_port "$p_hy2" "udp"; fi
    if [ $P_TUIC -eq 1 ]; then p_tuic=$(alloc_port "TUIC" 15000 58000); open_firewall_port "$p_tuic" "udp"; fi
    if [ $P_ANYTLS -eq 1 ]; then p_anytls=$(alloc_port "ANYTLS" 15000 58000); open_firewall_port "$p_anytls" "tcp"; fi
    if [ $P_SS -eq 1 ]; then p_ss=$(alloc_port "SHADOWSOCKS" 15000 58000); open_firewall_port "$p_ss" "both"; fi
    if [ $P_SNELL -eq 1 ]; then p_snell=$(alloc_port "SNELL" 15000 58000); open_firewall_port "$p_snell" "both"; fi
    if [ $P_MIERU -eq 1 ]; then p_mieru=$(alloc_port "MIERU" 15000 58000); open_firewall_port "$p_mieru" "tcp"; fi
    if [ $P_SUDOKU -eq 1 ]; then p_sudoku=$(alloc_port "SUDOKU" 15000 58000); open_firewall_port "$p_sudoku" "tcp"; fi

    local hy2_hop_active=0 hy2_hop_start="" hy2_hop_end=""
    if [ $P_HY2 -eq 1 ] && [ "$VPS_MODE" = "1" ] && [[ "$HY2_HOP_RANGE" =~ ^([0-9]+)-([0-9]+)$ ]]; then
        hy2_hop_start="${BASH_REMATCH[1]}"
        hy2_hop_end="${BASH_REMATCH[2]}"
        if [ "$hy2_hop_start" -ge 1024 ] && [ "$hy2_hop_end" -le 65535 ] && [ "$hy2_hop_start" -lt "$hy2_hop_end" ]; then
            setup_hy2_port_hopping "$hy2_hop_start" "$hy2_hop_end" "$p_hy2"
            hy2_hop_active=1
        fi
    fi

    local sub_port
    if [ "$VPS_MODE" = "2" ] && [ -n "$NAT_SUB_PORT" ]; then
        sub_port="$NAT_SUB_PORT"
        grep -v "^SUB_PORT=" "${CONF_DIR}/ports.env" > "${CONF_DIR}/ports.env.tmp" 2>/dev/null || true
        echo "SUB_PORT=${sub_port}" >> "${CONF_DIR}/ports.env.tmp"
        mv -f "${CONF_DIR}/ports.env.tmp" "${CONF_DIR}/ports.env"
    else
        sub_port=$(alloc_port "SUB_PORT" 25000 55000)
    fi

    # 3. 安全生成并校验 Sing-box 配置
    if [ $need_singbox -eq 1 ]; then
        show_progress 64 "正在生成并校验 Sing-box 按需配置..."
        export P_ARGO P_REALITY_VISION P_REALITY_GRPC P_ANYTLS P_HY2 P_TUIC P_SS ENABLE_TFO
        export p_argo_vl p_argo_tr p_rel_v p_rel_g p_anytls p_hy2 p_tuic p_ss
        export uuid_argo_vl uuid_argo_tr uuid_rel_v uuid_rel_g uuid_tuic
        export urlpath_vl urlpath_tr grpc_service REALITY_SNI TLS_SNI reality_priv reality_sid
        export pass_anytls pass_hy2 pass_tuic pass_ss ss_method WORK_DIR OUTBOUND_STRATEGY

        python3 - <<'PYEOF'
import json, os

def flag(name):
    return os.environ.get(name, "0") == "1"

tfo = flag("ENABLE_TFO")
work_dir = os.environ["WORK_DIR"]
reality_sni = os.environ["REALITY_SNI"]
tls_sni = os.environ["TLS_SNI"]
ob_strat = os.environ.get("OUTBOUND_STRATEGY", "prefer_ipv4")
inbounds = []

if flag("P_ARGO"):
    inbounds.append({
        "type": "vless",
        "tag": "argo-vless-in",
        "listen": "127.0.0.1",
        "listen_port": int(os.environ["p_argo_vl"]),
        "users": [{"uuid": os.environ["uuid_argo_vl"]}],
        "transport": {
            "type": "ws",
            "path": "/" + os.environ["urlpath_vl"],
            "max_early_data": 2048,
            "early_data_header_name": "Sec-WebSocket-Protocol"
        }
    })
    inbounds.append({
        "type": "trojan",
        "tag": "argo-trojan-in",
        "listen": "127.0.0.1",
        "listen_port": int(os.environ["p_argo_tr"]),
        "users": [{"password": os.environ["uuid_argo_tr"]}],
        "transport": {
            "type": "ws",
            "path": "/" + os.environ["urlpath_tr"],
            "max_early_data": 2048,
            "early_data_header_name": "Sec-WebSocket-Protocol"
        }
    })

if flag("P_REALITY_VISION"):
    inbounds.append({
        "type": "vless",
        "tag": "vless-reality-in",
        "listen": "::",
        "listen_port": int(os.environ["p_rel_v"]),
        "tcp_fast_open": tfo,
        "users": [{"uuid": os.environ["uuid_rel_v"], "flow": "xtls-rprx-vision"}],
        "tls": {
            "enabled": True,
            "server_name": reality_sni,
            "reality": {
                "enabled": True,
                "handshake": {"server": reality_sni, "server_port": 443},
                "private_key": os.environ["reality_priv"],
                "short_id": [os.environ["reality_sid"]]
            }
        }
    })

if flag("P_REALITY_GRPC"):
    inbounds.append({
        "type": "vless",
        "tag": "vless-reality-grpc-in",
        "listen": "::",
        "listen_port": int(os.environ["p_rel_g"]),
        "tcp_fast_open": tfo,
        "users": [{"uuid": os.environ["uuid_rel_g"]}],
        "transport": {"type": "grpc", "service_name": os.environ["grpc_service"]},
        "tls": {
            "enabled": True,
            "server_name": reality_sni,
            "reality": {
                "enabled": True,
                "handshake": {"server": reality_sni, "server_port": 443},
                "private_key": os.environ["reality_priv"],
                "short_id": [os.environ["reality_sid"]]
            }
        }
    })

if flag("P_ANYTLS"):
    inbounds.append({
        "type": "anytls",
        "tag": "anytls-in",
        "listen": "::",
        "listen_port": int(os.environ["p_anytls"]),
        "tcp_fast_open": tfo,
        "users": [{"password": os.environ["pass_anytls"]}],
        "padding_scheme": [
            "stop=8",
            "0=30-30",
            "1=100-400",
            "2=400-500,c,500-1000,c,500-1000,c,500-1000,c,500-1000",
            "3=9-9,500-1000",
            "4=500-1000",
            "5=500-1000",
            "6=500-1000",
            "7=500-1000"
        ],
        "tls": {
            "enabled": True,
            "server_name": tls_sni,
            "certificate_path": f"{work_dir}/cert/tls.crt",
            "key_path": f"{work_dir}/cert/tls.key"
        }
    })

if flag("P_HY2"):
    inbounds.append({
        "type": "hysteria2",
        "tag": "hy2-in",
        "listen": "::",
        "listen_port": int(os.environ["p_hy2"]),
        "users": [{"password": os.environ["pass_hy2"]}],
        "tls": {
            "enabled": True,
            "alpn": ["h3"],
            "certificate_path": f"{work_dir}/cert/tls.crt",
            "key_path": f"{work_dir}/cert/tls.key"
        }
    })

if flag("P_TUIC"):
    inbounds.append({
        "type": "tuic",
        "tag": "tuic-in",
        "listen": "::",
        "listen_port": int(os.environ["p_tuic"]),
        "users": [{"uuid": os.environ["uuid_tuic"], "password": os.environ["pass_tuic"]}],
        "congestion_control": "bbr",
        "zero_rtt_handshake": True,
        "tls": {
            "enabled": True,
            "alpn": ["h3"],
            "certificate_path": f"{work_dir}/cert/tls.crt",
            "key_path": f"{work_dir}/cert/tls.key"
        }
    })

if flag("P_SS"):
    inbounds.append({
        "type": "shadowsocks",
        "tag": "ss-in",
        "listen": "::",
        "listen_port": int(os.environ["p_ss"]),
        "tcp_fast_open": tfo,
        "method": os.environ["ss_method"],
        "password": os.environ["pass_ss"]
    })

cfg = {
    "log": {"level": "error", "timestamp": True},
    "dns": {
        "servers": [
            {
                "type": "local",
                "tag": "local"
            }
        ]
    },
    "inbounds": inbounds,
    "outbounds": [
        {
            "type": "direct",
            "tag": "direct",
            "domain_resolver": {
                "server": "local",
                "strategy": ob_strat
            }
        }
    ],
    "route": {
        "default_domain_resolver": "local"
    }
}

with open(f"{work_dir}/singbox.json", "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
PYEOF
        chmod 600 "${WORK_DIR}/singbox.json"

        if ! "${WORK_DIR}/sing-box" check -c "${WORK_DIR}/singbox.json" >/dev/null 2>&1; then
            echo -e "\n${RED}Sing-box 配置校验失败：${NC}"
            "${WORK_DIR}/sing-box" check -c "${WORK_DIR}/singbox.json"
            exit 1
        fi
        create_systemd_service "nyx-singbox" "Nyx Sing-box Core" "${WORK_DIR}/sing-box run -c ${WORK_DIR}/singbox.json"
    fi

    # 4. 按需启动独立进程 (Snell / Mieru / Sudoku / Argo)
    local snell_ok=0
    if [ $P_SNELL -eq 1 ] && [ -x "${WORK_DIR}/snell-server" ]; then
        show_progress 70 "正在启动 Snell v4 双栈服务..."
        cat > "${WORK_DIR}/snell.conf" <<EOF
[snell-server]
listen = ::0:${p_snell}
psk = ${pass_snell}
ipv6 = true
obfs = off
EOF
        chmod 600 "${WORK_DIR}/snell.conf"
        create_systemd_service "nyx-snell" "Nyx Snell v4" "${WORK_DIR}/snell-server -c ${WORK_DIR}/snell.conf"
        sleep 0.5
        if has_systemd && ! systemctl is-active --quiet nyx-snell.service; then
            sed -i "s|::0|0.0.0.0|g" "${WORK_DIR}/snell.conf"
            systemctl restart nyx-snell.service >/dev/null 2>&1
            sleep 0.5
        fi
        snell_ok=1
    fi

    local mieru_ok=0
    if [ $P_MIERU -eq 1 ] && [ -n "$mita_bin" ] && [ -x "$mita_bin" ]; then
        show_progress 73 "正在启动 Mieru (mita) 服务..."
        cat > "${WORK_DIR}/mieru.json" <<EOF
{
  "portBindings": [{"port": ${p_mieru}, "protocol": "TCP"}],
  "users": [{"name": "${mieru_user}", "password": "${pass_mieru}"}],
  "loggingLevel": "ERROR",
  "mtu": 1400
}
EOF
        chmod 600 "${WORK_DIR}/mieru.json"
        if [ $mita_systemd -eq 1 ]; then
            systemctl daemon-reload >/dev/null 2>&1 || true
            systemctl enable --now mita >/dev/null 2>&1 || systemctl restart mita >/dev/null 2>&1 || true
        else
            mkdir -p /var/run/mita /etc/mita /var/cache/mita
            nohup "$mita_bin" run >"${WORK_DIR}/mita.log" 2>&1 &
            echo $! > "${WORK_DIR}/mita.pid"
        fi
        local mw=0
        while [ ! -S /var/run/mita/mita.sock ] && [ $mw -lt 10 ]; do sleep 0.5; mw=$((mw+1)); done
        if [ -S /var/run/mita/mita.sock ]; then
            "$mita_bin" stop >/dev/null 2>&1 || true
            "$mita_bin" replace config "${WORK_DIR}/mieru.json" >/dev/null 2>&1 || "$mita_bin" apply config "${WORK_DIR}/mieru.json" >/dev/null 2>&1
            "$mita_bin" start >/dev/null 2>&1
            sleep 0.6
            ss -tlpn 2>/dev/null | grep -q ":${p_mieru}" && mieru_ok=1
        fi
    fi

    local sudoku_ok=0
    if [ $P_SUDOKU -eq 1 ] && [ -x "${WORK_DIR}/sudoku" ]; then
        show_progress 76 "正在启动 Sudoku 服务..."
        cat > "${WORK_DIR}/sudoku.json" <<EOF
{
  "mode": "server",
  "local_port": ${p_sudoku},
  "key": "${pass_sudoku}",
  "aead": "aes-128-gcm",
  "padding_min": 10,
  "padding_max": 30
}
EOF
        chmod 600 "${WORK_DIR}/sudoku.json"
        create_systemd_service "nyx-sudoku" "Nyx Sudoku" "${WORK_DIR}/sudoku -c ${WORK_DIR}/sudoku.json"
        sleep 0.4
        sudoku_ok=1
    fi

    local argo_domain="" argo_mode_desc="未启用"
    if [ $P_ARGO -eq 1 ]; then
        show_progress 80 "正在启动单 Argo 双路径分流器与隧道..."
        cat > "${WORK_DIR}/argo_router.py" <<EOF
import asyncio

async def relay(reader, writer):
    try:
        while True:
            chunk = await reader.read(65536)
            if not chunk:
                break
            writer.write(chunk)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass

async def handle_client(client_reader, client_writer):
    try:
        head = await asyncio.wait_for(client_reader.readuntil(b"\r\n\r\n"), timeout=10.0)
        first_line = head.split(b"\r\n", 1)[0]
        target_port = ${p_argo_vl}
        if b"/${urlpath_tr}" in first_line:
            target_port = ${p_argo_tr}
        upstream_reader, upstream_writer = await asyncio.open_connection("127.0.0.1", target_port)
        upstream_writer.write(head)
        await upstream_writer.drain()
        await asyncio.gather(
            relay(client_reader, upstream_writer),
            relay(upstream_reader, client_writer)
        )
    except Exception:
        try:
            client_writer.close()
        except Exception:
            pass

async def main():
    server = await asyncio.start_server(handle_client, "127.0.0.1", ${p_argo_entry})
    async with server:
        await server.serve_forever()

if __name__ == "__main__":
    asyncio.run(main())
EOF
        create_systemd_service "nyx-argo-router" "Nyx Argo WS Path Router" "/usr/bin/python3 ${WORK_DIR}/argo_router.py" "nyx-singbox.service"

        local ips=4
        [ -z "$server_ip" ] && [ -n "$server_ipv6" ] && ips=6

        if [ -n "$ARGO_TOKEN" ] && [ -n "$ARGO_DOMAIN" ]; then
            argo_domain="$ARGO_DOMAIN"
            argo_mode_desc="固定隧道 (${argo_domain} | 本地回源端口: http://127.0.0.1:${p_argo_entry})"
            create_systemd_service "nyx-cloudflared" "Nyx Cloudflare Argo Fixed Tunnel" \
                "${WORK_DIR}/cloudflared tunnel --no-autoupdate --edge-ip-version ${ips} run --token ${ARGO_TOKEN}" \
                "nyx-argo-router.service"
            sleep 1.5
        else
            rm -f "${WORK_DIR}/argo.log"
            create_systemd_service "nyx-cloudflared" "Nyx Cloudflare Argo Quick Tunnel" \
                "${WORK_DIR}/cloudflared tunnel --url http://127.0.0.1:${p_argo_entry} --no-autoupdate --edge-ip-version ${ips} --protocol http2 --logfile ${WORK_DIR}/argo.log" \
                "nyx-argo-router.service"

            local wait_s=0 switched=0
            while [ $wait_s -lt 45 ]; do
                wait_s=$((wait_s+1))
                argo_domain=$(grep -oE "https://[a-zA-Z0-9.-]+\.trycloudflare\.com" "${WORK_DIR}/argo.log" 2>/dev/null | head -n 1 | awk -F// '{print $2}')
                [ -n "$argo_domain" ] && break
                if [ $wait_s -eq 22 ] && [ $switched -eq 0 ]; then
                    switched=1
                    show_progress 85 "HTTP/2 隧道超时，自动切换 QUIC 协议重试..."
                    rm -f "${WORK_DIR}/argo.log"
                    has_systemd && systemctl stop nyx-cloudflared.service >/dev/null 2>&1 || true
                    create_systemd_service "nyx-cloudflared" "Nyx Cloudflare Argo Quick Tunnel" \
                        "${WORK_DIR}/cloudflared tunnel --url http://127.0.0.1:${p_argo_entry} --no-autoupdate --edge-ip-version ${ips} --protocol quic --logfile ${WORK_DIR}/argo.log" \
                        "nyx-argo-router.service"
                fi
                sleep 1
            done
            argo_mode_desc="临时隧道 (${argo_domain:-获取失败})"
        fi
    fi

    # 5. 生成完整客户端配置 (含 DoH + ECH + 测速组 + 国内分流)
    show_progress 92 "正在生成节点链接与带 DoH/分流的 Clash(Mihomo) 订阅..."
    local ips_meta=4
    [ -z "$server_ip" ] && [ -n "$server_ipv6" ] && ips_meta=6
    local isp node_tag
    isp=$(curl -${ips_meta} -s --connect-timeout 3 https://speed.cloudflare.com/meta 2>/dev/null | awk -F\" '{print $26"-"$18}' | sed -e 's/ /_/g' || true)
    node_tag=$(echo "$isp" | sed -e 's/_/%20/g' -e 's/,/%2C/g')
    [[ -z "$node_tag" || "$node_tag" == "-" ]] && node_tag="Nyx"

    local tfo_bool="false" tfo_q=""
    [ "$ENABLE_TFO" = "1" ] && { tfo_bool="true"; tfo_q="&tfo=1"; }

    local tls_skip_yaml="true" tls_insec_q="&insecure=1" tls_allow_insec_q="&allow_insecure=1"
    local tls_connect_host="$direct_host" tls_connect_yaml="$direct_yaml_host"
    if [ $TLS_IS_OFFICIAL -eq 1 ]; then
        tls_skip_yaml="false"
        tls_insec_q=""
        tls_allow_insec_q=""
        tls_connect_host="$TLS_SNI"
        tls_connect_yaml="$TLS_SNI"
    fi

    > "${WORK_DIR}/nodes.txt"
    > "${WORK_DIR}/surge.conf"

    cat > "${WORK_DIR}/clash.yaml" <<EOF
mixed-port: 7890
allow-lan: false
mode: rule
log-level: warning
ipv6: true
unified-delay: true
tcp-concurrent: true

dns:
  enable: true
  ipv6: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  default-nameserver:
    - 223.5.5.5
    - 119.29.29.29
  nameserver:
    - https://dns.alidns.com/dns-query
    - https://doh.pub/dns-query
  proxy-server-nameserver:
    - https://dns.alidns.com/dns-query
  fallback:
    - https://1.1.1.1/dns-query
    - https://dns.google/dns-query
  fallback-filter:
    geoip: true
    geoip-code: CN

proxies:
EOF

    local proxy_names=()
    local extra_lines=""

    if [ -n "$direct_host" ]; then
        if [ $P_REALITY_VISION -eq 1 ]; then
            local pn="${node_tag}-Reality-Vision"
            echo "vless://${uuid_rel_v}@${direct_host}:${p_rel_v}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${REALITY_SNI}&fp=chrome&pbk=${reality_pub}&sid=${reality_sid}&type=tcp${tfo_q}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: vless
    server: "${direct_yaml_host}"
    port: ${p_rel_v}
    uuid: ${uuid_rel_v}
    network: tcp
    tls: true
    udp: true
    tfo: ${tfo_bool}
    flow: xtls-rprx-vision
    servername: ${REALITY_SNI}
    reality-opts:
      public-key: ${reality_pub}
      short-id: "${reality_sid}"
    client-fingerprint: chrome
EOF
        fi

        if [ $P_HY2 -eq 1 ]; then
            local pn="${node_tag}-Hysteria2"
            local mport_q="" mport_yaml=""
            if [ $hy2_hop_active -eq 1 ]; then
                mport_q="&mport=${hy2_hop_start}-${hy2_hop_end}"
                mport_yaml="    ports: ${hy2_hop_start}-${hy2_hop_end}"
            fi
            echo "hysteria2://${pass_hy2}@${tls_connect_host}:${p_hy2}?sni=${TLS_SNI}${tls_insec_q}${mport_q}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: hysteria2
    server: "${tls_connect_yaml}"
    port: ${p_hy2}
${mport_yaml:+$mport_yaml
}    password: "${pass_hy2}"
    sni: ${TLS_SNI}
    skip-cert-verify: ${tls_skip_yaml}
    alpn:
      - h3
EOF
        fi

        if [ $P_TUIC -eq 1 ]; then
            local pn="${node_tag}-TUICv5"
            echo "tuic://${uuid_tuic}:${pass_tuic}@${tls_connect_host}:${p_tuic}?congestion_control=bbr&alpn=h3&sni=${TLS_SNI}&udp_relay_mode=native&reduce_rtt=1${tls_allow_insec_q}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: tuic
    server: "${tls_connect_yaml}"
    port: ${p_tuic}
    uuid: ${uuid_tuic}
    password: "${pass_tuic}"
    alpn:
      - h3
    reduce-rtt: true
    udp-relay-mode: native
    congestion-controller: bbr
    sni: ${TLS_SNI}
    skip-cert-verify: ${tls_skip_yaml}
EOF
        fi

        if [ $P_ANYTLS -eq 1 ]; then
            local pn="${node_tag}-AnyTLS"
            echo "anytls://${pass_anytls}@${tls_connect_host}:${p_anytls}?sni=${TLS_SNI}${tls_insec_q}${tfo_q}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: anytls
    server: "${tls_connect_yaml}"
    port: ${p_anytls}
    password: "${pass_anytls}"
    client-fingerprint: chrome
    udp: true
    tfo: ${tfo_bool}
    sni: ${TLS_SNI}
    skip-cert-verify: ${tls_skip_yaml}
EOF
        fi

        if [ $P_REALITY_GRPC -eq 1 ]; then
            local pn="${node_tag}-Reality-gRPC"
            echo "vless://${uuid_rel_g}@${direct_host}:${p_rel_g}?encryption=none&security=reality&sni=${REALITY_SNI}&fp=chrome&pbk=${reality_pub}&sid=${reality_sid}&type=grpc&serviceName=${grpc_service}&mode=gun${tfo_q}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: vless
    server: "${direct_yaml_host}"
    port: ${p_rel_g}
    uuid: ${uuid_rel_g}
    network: grpc
    tls: true
    udp: true
    tfo: ${tfo_bool}
    servername: ${REALITY_SNI}
    grpc-opts:
      grpc-service-name: ${grpc_service}
    reality-opts:
      public-key: ${reality_pub}
      short-id: "${reality_sid}"
    client-fingerprint: chrome
EOF
        fi

        if [ $P_MIERU -eq 1 ] && [ $mieru_ok -eq 1 ]; then
            local pn="${node_tag}-Mieru"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: mieru
    server: "${direct_yaml_host}"
    port: ${p_mieru}
    transport: TCP
    username: "${mieru_user}"
    password: "${pass_mieru}"
    multiplexing: MULTIPLEXING_LOW
    handshake-mode: HANDSHAKE_STANDARD
EOF
            extra_lines+="[Mieru]  server=${direct_yaml_host} | port=${p_mieru} | user=${mieru_user} | pass=${pass_mieru}\n"
        fi

        if [ $P_SUDOKU -eq 1 ] && [ $sudoku_ok -eq 1 ]; then
            local pn="${node_tag}-Sudoku"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: sudoku
    server: "${direct_yaml_host}"
    port: ${p_sudoku}
    key: "${pass_sudoku}"
    aead-method: aes-128-gcm
    padding-min: 10
    padding-max: 30
EOF
            extra_lines+="[Sudoku] server=${direct_yaml_host} | port=${p_sudoku} | key=${pass_sudoku} | aead=aes-128-gcm\n"
        fi

        if [ $P_SS -eq 1 ]; then
            local ss_b64 pn
            ss_b64=$(printf "%s" "${ss_method}:${pass_ss}" | base64 | tr -d '\n')
            pn="${node_tag}-Shadowsocks"
            echo "ss://${ss_b64}@${direct_host}:${p_ss}${tfo_q/\&/\?}#${pn}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: ss
    server: "${direct_yaml_host}"
    port: ${p_ss}
    cipher: ${ss_method}
    password: "${pass_ss}"
    udp: true
    tfo: ${tfo_bool}
EOF
        fi
    fi

    if [ $P_SNELL -eq 1 ] && [ $snell_ok -eq 1 ]; then
        if [ "$VPS_MODE" != "2" ] && [ -n "$server_ip" ]; then
            local pn="${node_tag}-Snell-v4"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: snell
    server: ${server_ip}
    port: ${p_snell}
    psk: "${pass_snell}"
    version: 4
    udp: true
    tfo: ${tfo_bool}
EOF
            local s_line="${pn} = snell, ${server_ip}, ${p_snell}, psk=${pass_snell}, version=4, reuse=true, tfo=${tfo_bool}"
            echo "$s_line" >> "${WORK_DIR}/surge.conf"
            extra_lines+="[Snell]  ${s_line}\n"
        fi
        if [ -n "$server_ipv6" ]; then
            local pn="${node_tag}-Snell-v6"
            proxy_names+=("$pn")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pn}"
    type: snell
    ip-version: ipv6
    server: "${server_ipv6}"
    port: ${p_snell}
    psk: "${pass_snell}"
    version: 4
    udp: true
    tfo: ${tfo_bool}
EOF
            local s_line6="${pn} = snell, ${server_ipv6}, ${p_snell}, psk=${pass_snell}, version=4, reuse=true, tfo=${tfo_bool}"
            echo "$s_line6" >> "${WORK_DIR}/surge.conf"
            extra_lines+="[Snell6] ${s_line6}\n"
        fi
    fi

    if [ $P_ARGO -eq 1 ] && [ -n "$argo_domain" ]; then
        local argo_domains=("$argo_domain" "cf.090227.xyz" "cloudflare.182682.xyz" "saas.sin.fan" "cf.877774.xyz" "skk.moe")
        local argo_labels=("Argo默认" "优选090227" "优选182682" "优选saas" "优选877774" "优选skk")

        for idx in "${!argo_domains[@]}"; do
            local d="${argo_domains[$idx]}" l="${argo_labels[$idx]}"
            local pnv="${node_tag}-VLESS-${l}"
            echo "vless://${uuid_argo_vl}@${d}:443?encryption=none&security=tls&sni=${argo_domain}&type=ws&host=${argo_domain}&path=%2F${urlpath_vl}%3Fed%3D2048#${pnv}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pnv")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pnv}"
    type: vless
    server: ${d}
    port: 443
    uuid: ${uuid_argo_vl}
    tls: true
    udp: true
    tfo: ${tfo_bool}
    servername: ${argo_domain}
    ech-opts:
      enable: true
      query-server-name: cloudflare-ech.com
    network: ws
    ws-opts:
      path: /${urlpath_vl}
      max-early-data: 2048
      early-data-header-name: Sec-WebSocket-Protocol
      headers:
        Host: ${argo_domain}
EOF
            local pnt="${node_tag}-Trojan-${l}"
            echo "trojan://${uuid_argo_tr}@${d}:443?security=tls&sni=${argo_domain}&type=ws&host=${argo_domain}&path=%2F${urlpath_tr}%3Fed%3D2048#${pnt}" >> "${WORK_DIR}/nodes.txt"
            proxy_names+=("$pnt")
            cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: "${pnt}"
    type: trojan
    server: ${d}
    port: 443
    password: "${uuid_argo_tr}"
    udp: true
    tfo: ${tfo_bool}
    sni: ${argo_domain}
    ech-opts:
      enable: true
      query-server-name: cloudflare-ech.com
    network: ws
    ws-opts:
      path: /${urlpath_tr}
      max-early-data: 2048
      early-data-header-name: Sec-WebSocket-Protocol
      headers:
        Host: ${argo_domain}
EOF
        done
    fi

    cat >> "${WORK_DIR}/clash.yaml" <<EOF

proxy-groups:
  - name: 🚀 节点选择
    type: select
    proxies:
      - ⚡ 自动测速
EOF
    for pname in "${proxy_names[@]}"; do echo "      - \"${pname}\"" >> "${WORK_DIR}/clash.yaml"; done

    cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: ⚡ 自动测速
    type: url-test
    url: https://www.gstatic.com/generate_204
    interval: 300
    tolerance: 50
    proxies:
EOF
    for pname in "${proxy_names[@]}"; do echo "      - \"${pname}\"" >> "${WORK_DIR}/clash.yaml"; done

    cat >> "${WORK_DIR}/clash.yaml" <<EOF
  - name: 🎯 全球直连
    type: select
    proxies:
      - DIRECT

rules:
  - GEOIP,LAN,DIRECT,no-resolve
  - DOMAIN-SUFFIX,cn,🎯 全球直连
  - GEOIP,CN,🎯 全球直连
  - MATCH,🚀 节点选择
EOF

    base64 "${WORK_DIR}/nodes.txt" | tr -d '\n' > "${WORK_DIR}/sub.txt"
    local sub_token
    sub_token=$(get_or_create_sub_token)
    rm -rf "$WEB_ROOT"
    mkdir -p "${WEB_ROOT}/${sub_token}"
    cp -f "${WORK_DIR}/nodes.txt" "${WORK_DIR}/sub.txt" "${WORK_DIR}/clash.yaml" "${WORK_DIR}/surge.conf" "${WEB_ROOT}/${sub_token}/" 2>/dev/null || true

    show_progress 97 "正在启动安全订阅服务..."
    start_sub_server "$sub_port" "$sub_token" "$SUB_TIMEOUT"

    local sub_host=""
    if [ -n "$server_ip" ]; then sub_host="$server_ip"
    elif [ -n "$server_ipv6" ]; then sub_host="[${server_ipv6}]"
    else sub_host="${argo_domain:-127.0.0.1}"; fi

    local sub_url="http://${sub_host}:${sub_port}/${sub_token}/sub.txt"
    local clash_url="http://${sub_host}:${sub_port}/${sub_token}/clash.yaml"
    local cert_desc="自签名证书 (${TLS_SNI})"
    [ $TLS_IS_OFFICIAL -eq 1 ] && cert_desc="ACME 正式证书 (${TLS_SNI}，已配置自动续期)"
    local hop_desc="未开启"
    [ $hy2_hop_active -eq 1 ] && hop_desc="UDP ${hy2_hop_start}-${hy2_hop_end} -> ${p_hy2}"
    local sub_mode_desc="限时 15 分钟自动关闭 (防暴露，随时用 nyx 重开)"
    [ "$SUB_TIMEOUT" -eq 0 ] && sub_mode_desc="长期常驻运行 (可用 nyx sub-off 随时关闭)"

    cat > "${WORK_DIR}/info.txt" <<EOF
============================ Nyx v${NYX_VERSION} 部署汇总 ============================
[系统与网络配置]
  - 内核调优 : BBR + FQ + 自适应大缓冲 + MTU探测 | TFO=${ENABLE_TFO}
  - 出站策略 : ${OUTBOUND_STRATEGY}
  - 伪装域名 : Reality=${REALITY_SNI} | 证书=${cert_desc}
  - Argo模式 : ${argo_mode_desc}
  - Hy2 跳跃 : ${hop_desc}
  - 开机自启 : $(has_systemd && echo "已注册 Systemd 服务 (VPS重启自动恢复)" || echo "后台守护模式")
  - 订阅策略 : ${sub_mode_desc}

[通用 URI 节点链接]
$(cat "${WORK_DIR}/nodes.txt")

[额外参数明细 (Snell / Mieru / Sudoku)]
$(echo -e "${extra_lines:-无额外独立参数}")
============================ 订阅导入链接 ============================
1. 通用在线订阅 (v2rayN / Shadowrocket / Karing / NekoBox):
${sub_url}

2. 一键深度导入:
sub://${sub_url}

3. Clash Verge Rev / Mihomo 一键导入 (内置 DoH + ECH + 国内直连分流):
clash://install-config?url=${clash_url}

4. Clash / Mihomo YAML 直链:
${clash_url}

============================ 快捷运维管理 ============================
  在终端直接输入  nyx  即可呼出交互式中文管理面板！
  CLI命令: nyx {menu|sni|info|status|sub-on|sub-off|restart|update|self-update|outbound|version|install|uninstall}
========================================================================
EOF
    chmod 600 "${WORK_DIR}/info.txt"

    show_progress 100 "全部所选协议部署完成！"
    sleep 0.5
    clear
    cat "${WORK_DIR}/info.txt"
}

# ------------------------------------------------------------------------------
# 交互式中文管理面板
# ------------------------------------------------------------------------------
show_management_menu() {
    while true; do
        clear
        print_banner
        echo -e "  ${YELLOW}1.${NC} 查看所有节点链接与订阅地址"
        echo -e "  ${YELLOW}2.${NC} 查看服务运行状态与已放行端口"
        echo -e "  ${YELLOW}3.${NC} 临时开启订阅链接 (15分钟自动关闭)"
        echo -e "  ${YELLOW}4.${NC} 立即关闭订阅服务并封堵订阅端口"
        echo -e "  ${YELLOW}5.${NC} 重启所有代理服务"
        echo -e "  ${YELLOW}6.${NC} 在线更新 Sing-box / Cloudflared 至最新官方版"
        echo -e "  ${YELLOW}7.${NC} 切换出站 IP 优先级 (IPv4优先 / IPv6优先 / 仅IPv4)"
        echo -e "  ${GREEN}8.${NC} ${BOLD}伪装域名 (SNI) 智能优选与一键热更换${NC} (大站测速/同段扫描/体检)"
        echo -e "  ${YELLOW}9.${NC} 重新选择协议 / 修改配置 (支持保留原端口与密钥)"
        echo -e " ${CYAN}10.${NC} 检查版本与在线自更新 Nyx 脚本"
        echo -e " ${RED}11.${NC} 彻底卸载清理 (自动回滚防火墙与端口跳跃规则)"
        echo -e "  ${YELLOW}0.${NC} 退出面板"
        echo -e "${CYAN}========================================================================${NC}"

        local opt=""
        prompt_read "请输入操作编号 [0-11]: " opt
        echo ""
        case "$opt" in
            1) [ -f "${WORK_DIR}/info.txt" ] && cat "${WORK_DIR}/info.txt" || echo -e "${RED}暂无部署信息${NC}" ;;
            2) cmd_status ;;
            3) cmd_sub_on 15 ;;
            4) cmd_sub_off ;;
            5) cmd_restart ;;
            6) cmd_update_core ;;
            7) cmd_switch_outbound ;;
            8) cmd_sni_tool ;;
            9) deploy_all ;;
            10)
                cmd_version
                echo ""
                local do_upd=""
                prompt_read "是否立即从 GitHub 拉取并自更新 Nyx 脚本? [y/N]: " do_upd
                [[ "${do_upd:-N}" =~ ^[Yy]$ ]] && cmd_self_update
                ;;
            11)
                local confirm=""
                prompt_read "确认彻底卸载并清理所有配置与防火墙规则? [y/N]: " confirm
                [[ "${confirm:-N}" =~ ^[Yy]$ ]] && cmd_uninstall
                ;;
            0) exit 0 ;;
            *) echo -e "${RED}无效选项，请重新输入。${NC}" ;;
        esac
        echo ""
        local pause=""
        prompt_read "按回车键返回 Nyx 管理面板..." pause
    done
}

# ------------------------------------------------------------------------------
# 主入口路由
# ------------------------------------------------------------------------------
case "${1:-}" in
    -v|--version|version)
        cmd_version
        exit 0
        ;;
esac

check_root
install_self_cli

if [ $# -eq 0 ]; then
    if [ "$AUTO_MODE" = "1" ] || [ -n "$PROTOCOLS" ]; then
        deploy_all
    elif [ -f "${WORK_DIR}/info.txt" ]; then
        show_management_menu
    else
        deploy_all
    fi
else
    case "$1" in
        install)     deploy_all ;;
        menu)        show_management_menu ;;
        sni)         cmd_sni_tool ;;
        info)        [ -f "${WORK_DIR}/info.txt" ] && cat "${WORK_DIR}/info.txt" || echo -e "${RED}尚未部署，请先运行 nyx install${NC}" ;;
        status)      cmd_status ;;
        sub-on)      cmd_sub_on "${2:-15}" ;;
        sub-off)     cmd_sub_off ;;
        restart)     cmd_restart ;;
        update)      cmd_update_core ;;
        self-update) cmd_self_update ;;
        outbound)    cmd_switch_outbound ;;
        uninstall)   cmd_uninstall ;;
        *)
            echo -e "Nyx v${NYX_VERSION} 用法:"
            echo -e "  nyx {menu|install|sni|info|status|sub-on [分钟]|sub-off|restart|update|self-update|outbound|version|uninstall}"
            exit 1
            ;;
    esac
fi
