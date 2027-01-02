#!/bin/bash
# ==============================================================================
#  _   _
# | \ | |_   ___  __
# |  \| | | | \ \/ /   Nyx - 模块化代理部署套件
# | |\  | |_| |>  <    轻量克制 · 协议自选 · 反指纹加固 · 主流客户端兼容
# |_| \_|\__, /_/\_\
#        |___/
# ==============================================================================
# 适用环境：普通 Linux VPS / NAT VPS | 常规线路优化
# 核心特性：
#   1. 纯单核极简按需组装（Sing-box 1.12+），提供 4 套场景方案 + 11 协议自由多选
#   2. 单 Argo 隧道三路径复用（VMess-WS + VLESS-WS + Trojan-WS），全平台兜底路径
#   3. 双 YAML 兼容订阅体系（clash.yaml 现代版 + clash-legacy.yaml 老客户端专用版）
#   4. 反指纹 与 SNI 优选：
#      - 全球 30 独立大站并发体检 + /24 同网段邻居扫描 + 自定义域名 4 重体检
#      - 单机动态随机 AnyTLS padding_scheme + 标准 TCP 443 空闲优先分配
#      - 零依赖纯 Python 终端二维码（免公网明文 HTTP 订阅即可安全扫码导入）
#   5. 长效运维：语义化版本 | 语法预检自更新 | Systemd 自启 | 防火墙台账回滚（卸载含校验与报告）
# ==============================================================================

set -u
export PATH=$PATH:/usr/local/bin:/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin

# ------------------------------------------------------------------------------
# 版本与仓库元数据（每次迭代升级仅需递增 NYX_VERSION 与 NYX_BUILD_DATE）
# ------------------------------------------------------------------------------
NYX_VERSION="1.2.0"
NYX_BUILD_DATE="2027-01-02"
NYX_CHANNEL="stable"
REPO_RAW_URL="https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh"

# 全局路径规范（统一为 Nyx 命名空间）
WORK_DIR="/opt/nyx"
CONF_DIR="/etc/nyx"
WEB_ROOT="/var/www/nyx"
BIN_LINK="/usr/local/bin/nyx"
SYSCTL_CONF="/etc/sysctl.d/99-nyx-net.conf"

# Nyx 暗夜紫克制色板（自动适配 256 色与基础 16 色终端）
if [[ "${TERM:-}" == *"256color"* ]] || [[ "${COLORTERM:-}" == *"truecolor"* ]]; then
    BRAND='\033[38;5;141m'
else
    BRAND='\033[0;35m'
fi
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
DIM='\033[90m'
BOLD='\033[1m'
NC='\033[0m'

# 面板边框 (纯展示; 标题与底边宽度由调用方决定, 输出与原内联写法一致)
panel_top() { echo -e "${BRAND}╭─ $1${NC}"; }
panel_bottom() {
    local dashes="" width="${1:-70}"
    # 窄终端收窄底边, 避免折行乱版 (纯展示)
    local tw; tw=$(term_width)
    [ "$width" -ge "$tw" ] && width=$((tw - 1))
    printf -v dashes '%*s' "$width" ''
    echo -e "${DIM}╰${dashes// /─}${NC}"
}

# 终端宽度 (列): COLUMNS > tput > 80; 下限 40 上限 100
term_width() {
    local w="${COLUMNS:-}"
    [[ "$w" =~ ^[0-9]+$ ]] || w=$(tput cols 2>/dev/null || echo 80)
    [[ "$w" =~ ^[0-9]+$ ]] || w=80
    [ "$w" -lt 40 ] && w=40
    [ "$w" -gt 100 ] && w=100
    echo "$w"
}

# 面板行: 左侧竖线 + 两空格缩进, 全面板统一
panel_row() { echo -e "${DIM}│${NC}  $1"; }

# 状态图标统一: on=绿圆点 off=灰空心 warn=黄三角

# ------------------------------------------------------------------------------
# 环境变量默认值（支持无交互一键部署）
# 示例：AUTO_MODE=1 PROTOCOLS="A" SNI="auto" PREFER_443=1 bash nyx.sh
# ------------------------------------------------------------------------------
AUTO_MODE="${AUTO_MODE:-0}"
VPS_MODE="${VPS_MODE:-}"
NAT_SUB_PORT="${NAT_SUB_PORT:-}"          # NAT 模式订阅端口 (与 SUB_PORT 同义, 双设须一致)
SUB_PORT_INPUT="${SUB_PORT:-}"             # 指定订阅端口 (空=随机分配/沿用已保存, 与 SUB_HTTPS 正交)
PROTOCOLS="${PROTOCOLS:-}"
CERT_MODE="${CERT_MODE:-}"                 # self | acme
ACME_DOMAIN="${ACME_DOMAIN:-}"
REALITY_SNI="${SNI:-${REALITY_SNI:-}}"     # 具体域名 或 "auto" 自动优选
REALITY_DOMAIN="${REALITY_DOMAIN:-}"       # Reality 自有域名伪装: 域名=启用, none=关 (空=向导询问/沿用已保存, 默认关)
REALITY_OWN_ACTIVE=0                       # 部署期状态: 自有域名伪装是否已生效
REALITY_DEST_HOST=""                       # Reality handshake 目标 (默认=SNI 域名, 自有域名时=127.0.0.1)
REALITY_DEST_PORT=443                      # Reality handshake 目标端口
REALITY_OWN_SITE_PORT=""                   # 本机静态站端口 (仅 127.0.0.1)
REALITY_OWN_FALLBACK_REASON=""             # 部署期状态: 自有域名伪装回退原因 (Naive 同域名同因降级合并明示)
NAIVE="${NAIVE:-}"                         # 1=强制启用 NaiveProxy (可叠加方案 A/B/C) | 0=强制关闭 | 空=由协议选择决定
NAIVE_DOMAIN="${NAIVE_DOMAIN:-}"           # NaiveProxy 域名 (必须有域名): 域名=用该域名, none=明确不用, 空=按优先级沿用
NAIVE_PORT_INPUT="${NAIVE_PORT:-}"         # NaiveProxy 指定端口 (空=随机高位/沿用已保存; 拒绝 80/443)
NAIVE_ACTIVE=0                             # 部署期状态: NaiveProxy 是否已生效 (域名/证书就绪)
NAIVE_RESOLVED_DOMAIN=""                   # 部署期状态: NaiveProxy 生效域名
NAIVE_CERT_PATH=""                         # 部署期状态: NaiveProxy 证书文件 (三情形解析结果)
NAIVE_KEY_PATH=""                          # 部署期状态: NaiveProxy 私钥文件
NAIVE_SKIP_REASON=""                       # 部署期状态: NaiveProxy 被跳过原因 (info 明示)
ARGO_TOKEN="${ARGO_TOKEN:-}"
ARGO_DOMAIN="${ARGO_DOMAIN:-}"
ENABLE_ECH="${ENABLE_ECH:-}"               # 0 | 1 (默认 0，规避弱网与旧内核兼容问题)
PREFER_443="${PREFER_443:-}"               # 1 | 0 (TCP 443 空闲时是否优先用于主力直连)
ENABLE_TFO="${ENABLE_TFO:-}"               # 0 | 1
HY2_HOP_RANGE="${HY2_HOP_RANGE:-}"         # auto | 起始-结束 | none (空=沿用现状态)
HY2_OBFS="${HY2_OBFS:-}"                   # 1 | 0 salamander 混淆 (空=沿用现状态, 新装默认 1)
OUTBOUND_STRATEGY="${OUTBOUND_STRATEGY:-}" # prefer_ipv4 | prefer_ipv6 | ipv4_only
SUB_TIMEOUT="${SUB_TIMEOUT:-}"             # 900 | 0
KEEP_CREDS="${KEEP_CREDS:-}"               # 1 | 0
SUB_HTTPS="${SUB_HTTPS:-}"                 # 1 | 0 IP 证书加密订阅 (空=沿用现状态, 默认 0)
WARP_UNLOCK="${WARP_UNLOCK:-}"             # 1 | 0 WARP 路由解锁 (空=沿用现状态, 默认 0)
WARP_UNLOCK_DOMAINS="${WARP_UNLOCK_DOMAINS:-}" # 逗号分隔域名后缀, 空=内置解锁清单 (整表覆盖基础清单)
WARP_EXTRA_DOMAINS="${WARP_EXTRA_DOMAINS:-}"   # 基础清单外追加走 WARP 的域名后缀 (空=沿用已保存, none=清空)
WARP_DIRECT_DOMAINS="${WARP_DIRECT_DOMAINS:-}" # 直连例外域名后缀, 优先级最高 (空=沿用已保存, none=清空)
SAVE_IP="${SAVE_IP:-}"                       # 1 | 0 出口救援 WARP 全局出站 (空=沿用现状态, 默认 0)
NYX_SKIP_PREFLIGHT="${NYX_SKIP_PREFLIGHT:-0}" # 1=跳过部署前体检 (只读检测, 默认执行)

# ------------------------------------------------------------------------------
# 品牌横幅、分割线与基础工具
# ------------------------------------------------------------------------------
print_divider() {
    local dashes="" width
    width=$(term_width); [ "$width" -gt 72 ] && width=72
    printf -v dashes '%*s' "$width" ''
    echo -e "${DIM}${dashes// /─}${NC}"
}

print_banner() {
    echo -e "${BRAND}${BOLD}   _   _${NC}"
    echo -e "${BRAND}${BOLD}  | \\ | |_   ___  __${NC}     ${BOLD}Nyx Modular Proxy Suite${NC}"
    echo -e "${BRAND}${BOLD}  |  \\| | | | \\ \\/ /${NC}     ${CYAN}v${NYX_VERSION} (${NYX_CHANNEL})${NC} ${DIM}· Sing-box 1.12+ · ${NYX_BUILD_DATE}${NC}"
    echo -e "${BRAND}${BOLD}  | |\\  | |_| |>  < ${NC}     ${DIM}普通 Linux VPS 轻量按需代理与运维套件${NC}"
    echo -e "${BRAND}${BOLD}  |_| \\_|\\__, /_/\\_${NC}"
    echo -e "${BRAND}${BOLD}         |___/${NC}"
    print_divider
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

# 原子替换文件: 先复制到目标同目录临时文件, 再 rename 覆盖。
# 禁止 cp 原地覆盖运行中的脚本自身: 同 inode 截断重写后, Bash 会按旧偏移
# 继续读新文件并执行函数碎片 (v1.0.7 自更新事故)。rename 后运行中进程
# 仍持有旧 inode, 不受影响。
atomic_replace_file() {
    local src="$1" dest="$2"
    local tmp="${dest}.tmp.$$"
    mkdir -p "$(dirname "$dest")" 2>/dev/null || return 1
    rm -f "$tmp"
    if cp -f "$src" "$tmp" && chmod +x "$tmp" && mv -f "$tmp" "$dest"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

install_self_cli() {
    local src_path=""
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
        src_path=$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "")
    fi
    if [ -n "$src_path" ] && [ -f "$src_path" ] && [ "$src_path" != "$BIN_LINK" ] && [[ "$src_path" != /dev/fd/* ]]; then
        atomic_replace_file "$src_path" "$BIN_LINK" || true
    elif [ ! -x "$BIN_LINK" ] && [[ "$REPO_RAW_URL" != *"YOUR_GITHUB_USER"* ]]; then
        local tmp_dl="${BIN_LINK}.tmp.$$"
        mkdir -p "$(dirname "$BIN_LINK")" 2>/dev/null || true
        if curl -fsSL "$REPO_RAW_URL" -o "$tmp_dl" 2>/dev/null && chmod +x "$tmp_dl"; then
            mv -f "$tmp_dl" "$BIN_LINK" 2>/dev/null || rm -f "$tmp_dl"
        else
            rm -f "$tmp_dl"
        fi
    fi
}

show_progress() {
    local pct=$1
    local msg="$2"
    local width=28
    local filled=$((pct * width / 100))
    local empty=$((width - filled))
    local bar_filled="" bar_empty=""
    [ $filled -gt 0 ] && bar_filled=$(printf "%${filled}s" | tr ' ' '━')
    [ $empty -gt 0 ] && bar_empty=$(printf "%${empty}s" | tr ' ' '─')
    printf "\r\033[K  ${BRAND}%s${DIM}%s${NC} ${YELLOW}%3d%%${NC} ${DIM}│${NC} %s" "$bar_filled" "$bar_empty" "$pct" "$msg"
}

install_deps() {
    local deps=("curl" "tar" "unzip" "python3" "openssl" "jq")
    local missing=()
    for dep in "${deps[@]}"; do
        command -v "$dep" >/dev/null 2>&1 || missing+=("$dep")
    done
    [ ${#missing[@]} -eq 0 ] && return 0

    show_progress 8 "正在安装缺失依赖: ${missing[*]}..."
    manifest_set "DEPS_INSTALLED" "${missing[*]} iproute2 socat cron"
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

# ------------------------------------------------------------------------------
# 组件版本锁定与供应链校验 (v1.0.3 M1)
# 升级组件 = 改版本号 + 同步更新对应 sha256 (取自上游 Release 资产 digest)。
# 校验失败一律中止该组件下载并明确报错, 绝不落盘未校验文件。
# ------------------------------------------------------------------------------
PIN_SINGBOX_VER="1.14.13"
PIN_CLOUDFLARED_VER="2026.12.2"
PIN_SNELL_VER="4.1.1"
PIN_MIERU_VER="3.41.0"
PIN_SUDOKU_TAG="v0.5.2-2"
PIN_ACME_VER="3.1.8"

pinned_sha256() {
    # $1=组件 $2=架构标识; 输出期望 sha256, 无锁定记录时输出空
    case "$1:$2" in
        sing-box:linux-amd64)    echo "330664c1c5e10594ca2800a92365459afff3edaf1fae23d8231704f9c136bdb6" ;;
        sing-box:linux-arm64)    echo "7575d2f2cbf7b94a69d3d2d14e7c999eb1f26ead5b8fed0679e3170a0fe70b6b" ;;
        sing-box:linux-armv7)    echo "9ccee188c5dd4657349b4d238c9fc343b999f1cf0684ec1281d626ccfa09a9f8" ;;
        sing-box:linux-386)      echo "a30f328d8f746cb9929d4dff5b432b82a2b5a4577f59bbef6307b996505c2a1a" ;;
        cloudflared:linux-amd64) echo "758796d8fdea3c095a6899865e50a7a80b99d12d63a6e0e881ac14dcb1da51c2" ;;
        cloudflared:linux-arm64) echo "4dcab96c353485a9b7f3919c2762f2875560553469460c821a696b6f16e2d947" ;;
        cloudflared:linux-arm)   echo "e175a36a85d351d0eb2078bd1f7b7b1ce65330644ab85ce30849244f4eb60010" ;;
        cloudflared:linux-386)   echo "ebd67ce26bd6853563b4c1d54ab08f9a48dae125a5de07fd3274c9e1dccc85a2" ;;
        snell:linux-amd64)       echo "cc2271b79c7506888b34e651e8741b3aa7fc7d5f60aa65ef8bb096f3313a193b" ;;
        snell:linux-aarch64)     echo "38d4cdc03dcdb3608af8594df83e1795265167fafc5d802f815148908902d758" ;;
        snell:linux-armv7l)      echo "d00b98ed803be4039f0f0630b810932cd3d3d87ee3e6ed224106fdc63347d8e6" ;;
        snell:linux-i386)        echo "09579fceebf69ff291453b8e252a9f74c7ca82246ec8572a6e2376008df25ae1" ;;
        mieru:amd64)             echo "beaf10829015bc7edebdbdd4dc5cbe1a522f4dbb244ab38f3c97508906b0bd99" ;;
        mieru:arm64)             echo "786289b8be6a876ba6c6e107077d5895c5f1bd33ff5f96508f61af1e85c4046d" ;;
        sudoku:linux-amd64)      echo "60d7332cce3e7487d05b053a59e34d757e0aec9641739a16b97a550d13dfb876" ;;
        sudoku:linux-arm64)      echo "9359af0ecbb0a13d87243ece4b71671d405b0ff4772a44d764dd9663f2e9b9b4" ;;
        acme:tarball)            echo "86aaff8ad8b4fd1c93a3fd376d2f7a90640d904fd84ccb28fdb60bdd72a1a3a7" ;;
        *) echo "" ;;
    esac
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" 2>/dev/null | awk '{print $1}'
    else
        python3 -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1" 2>/dev/null
    fi
}

# 下载到临时文件 -> sha256 校验 -> 原子替换目标; 任一步失败返回 1 且不触碰目标
# $1=URL $2=目标路径 $3=期望 sha256 (空=无锁定记录, 拒绝下载)
download_verified() {
    local url="$1" dest="$2" want="$3"
    if [ -z "$want" ]; then
        echo -e "\n${RED}供应链校验: ${dest##*/} 无锁定校验和记录, 已拒绝下载 (架构可能不受支持)。${NC}" >&2
        return 1
    fi
    local tmp="${dest}.download.$$"
    rm -f "$tmp"
    if ! curl -fsSL --connect-timeout 15 "$url" -o "$tmp"; then
        echo -e "\n${RED}下载失败: ${url}${NC}" >&2
        rm -f "$tmp"
        return 1
    fi
    local got
    got=$(sha256_of "$tmp")
    if [ "$got" != "$want" ]; then
        echo -e "\n${RED}供应链校验失败: ${dest##*/} sha256 不匹配, 已丢弃下载文件。${NC}" >&2
        echo -e "  期望: ${want}\n  实际: ${got:-<无法计算>}" >&2
        rm -f "$tmp"
        return 1
    fi
    mv -f "$tmp" "$dest"
    return 0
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

is_tcp_443_available() {
    if ! command -v ss >/dev/null 2>&1; then
        return 0
    fi
    local line
    line=$(ss -tlnp 2>/dev/null | grep -E '(:|\])443[[:space:]]' || true)
    [ -z "$line" ] && return 0
    # 若 443 正被本套件的 sing-box 占用，重装时依然视为可用
    echo "$line" | grep -q "sing-box" && return 0
    return 1
}

# ------------------------------------------------------------------------------
# 语义化版本号比对与在线安全自更新机制
# ------------------------------------------------------------------------------
compare_semver() {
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
    curl -fsSL --connect-timeout 6 "${REPO_RAW_URL}?t=$(date +%s)" 2>/dev/null \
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

    panel_top "Nyx 版本与组件信息"
    echo -e "${DIM}│${NC}  Nyx 脚本版本   : ${GREEN}v${NYX_VERSION}${NC} ${DIM}(${NYX_CHANNEL} | 构建日期: ${NYX_BUILD_DATE})${NC}"
    echo -e "${DIM}│${NC}  已部署配置版本 : ${YELLOW}${deployed_ver}${NC}"
    echo -e "${DIM}│${NC}  Sing-box 核心  : ${sb_ver:-未知}"
    echo -e "${DIM}│${NC}  Cloudflared    : ${cf_ver:-未知}"
    echo -e "${DIM}│${NC}  更新源地址     : ${DIM}${REPO_RAW_URL}${NC}"

    if [[ "$REPO_RAW_URL" != *"YOUR_GITHUB_USER"* ]]; then
        local remote_v
        remote_v=$(fetch_remote_nyx_version)
        if [ -n "$remote_v" ]; then
            local cmp
            cmp=$(compare_semver "$NYX_VERSION" "$remote_v" 2>/dev/null || echo "eq")
            if [ "$cmp" = "gt" ]; then
                echo -e "${DIM}│${NC}  远端最新版本   : ${GREEN}v${remote_v} (发现新版本！可执行 nyx self-update 升级)${NC}"
            else
                echo -e "${DIM}│${NC}  远端最新版本   : ${GREEN}v${remote_v} (已是最新)${NC}"
            fi
        fi
    fi
    panel_bottom
}

cmd_self_update() {
    echo -e "${CYAN}正在检查 Nyx 脚本更新 (Release 渠道 + SHA256SUMS 校验)...${NC}"
    local repo_slug="zwaxdapkun/Nyx"
    local latest_tag
    latest_tag=$(get_github_latest_tag "$repo_slug" "")
    if [ -z "$latest_tag" ]; then
        echo -e "${RED}无法获取最新 Release 版本，请检查网络连接。${NC}"
        return 1
    fi
    local remote_ver="${latest_tag#v}"
    local cmp
    cmp=$(compare_semver "$NYX_VERSION" "$remote_ver" 2>/dev/null || echo "eq")
    echo -e "  本地版本: ${YELLOW}v${NYX_VERSION}${NC}  --->  最新 Release: ${GREEN}v${remote_ver}${NC}"
    if [ "$cmp" = "lt" ]; then
        echo -e "${YELLOW}最新 Release 低于本地版本，已拒绝降级覆盖。${NC}"
        return 0
    fi
    if [ "$cmp" = "eq" ]; then
        local force_upd=""
        prompt_read "当前已是最新版本，是否仍强制覆盖更新? [y/N]: " force_upd
        if [[ ! "${force_upd:-N}" =~ ^[Yy]$ ]]; then
            echo -e "${GREEN}已取消覆盖。${NC}"
            return 0
        fi
    fi

    mkdir -p "$WORK_DIR"
    local tmp_script="${WORK_DIR}/nyx_update.tmp.sh"
    local sums_file="${WORK_DIR}/SHA256SUMS.tmp"
    if ! curl -fsSL --connect-timeout 15 \
            "https://github.com/${repo_slug}/releases/download/${latest_tag}/SHA256SUMS" -o "$sums_file"; then
        echo -e "${RED}该 Release 未附 SHA256SUMS，无法校验，已中止更新。${NC}"
        rm -f "$sums_file"
        return 1
    fi
    local want_sha
    want_sha=$(awk '$2 ~ /(^|\/)nyx\.sh$/ {print $1}' "$sums_file" | head -n 1)
    rm -f "$sums_file"
    if ! download_verified "https://raw.githubusercontent.com/${repo_slug}/${latest_tag}/nyx.sh" \
            "$tmp_script" "$want_sha"; then
        echo -e "${RED}远端脚本下载或校验失败，已中止更新，本地命令未受影响。${NC}"
        rm -f "$tmp_script"
        return 1
    fi
    if ! bash -n "$tmp_script" >/dev/null 2>&1; then
        echo -e "${RED}远端脚本语法预检未通过，已拒绝覆盖本地命令以确保安全！${NC}"
        rm -f "$tmp_script"
        return 1
    fi
    cp -f "$BIN_LINK" "${BIN_LINK}.bak" 2>/dev/null || true
    if ! atomic_replace_file "$tmp_script" "$BIN_LINK"; then
        echo -e "${RED}新版脚本替换失败，本地命令未受影响。${NC}"
        rm -f "$tmp_script"
        return 1
    fi
    rm -f "$tmp_script"
    echo -e "${GREEN}✔ Nyx 已安全更新至 v${remote_ver} (校验和已验证，旧版备份于 ${BIN_LINK}.bak)。${NC}"
    echo -e "${CYAN}请重新运行 nyx 使用新版本。${NC}"
    # 替换成功后立即退出: 当前进程运行的是旧版脚本, 不得再继续读取脚本文件
    exit 0
}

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

# 可用公网 IPv6 字面量判定 (纯函数): 含冒号且非回环/链路本地/ULA
is_usable_ipv6() {
    case "$1" in
        *:*)
            case "$1" in
                ::1|::|fe8*|fe9*|fea*|feb*|fc*|fd*|FE8*|FE9*|FEA*|FEB*|FC*|FD*) return 1 ;;
                *) return 0 ;;
            esac ;;
        *) return 1 ;;
    esac
}

get_server_ipv6() {
    local ip6=""
    ip6=$(curl -s6 --connect-timeout 4 https://api64.ipify.org 2>/dev/null | tr -d '\n\r ')
    is_usable_ipv6 "$ip6" || ip6=""
    [ -z "$ip6" ] && ip6=$(curl -s6 --connect-timeout 4 https://ipv6.icanhazip.com 2>/dev/null | tr -d '\n\r ')
    is_usable_ipv6 "$ip6" || ip6=""
    if [ -z "$ip6" ]; then
        local cand
        for cand in $(ip -6 addr show scope global 2>/dev/null | grep inet6 | awk '{print $2}' | cut -d/ -f1); do
            if is_usable_ipv6 "$cand"; then ip6="$cand"; break; fi
        done
    fi
    echo "$ip6"
}

# --- IPv6 完整性助手 (纯函数, 供部署/状态/测试共用) ---
# 地址族代码: dual | v6only | v4only | none ($1=公网IPv4 $2=公网IPv6)
addr_family_code() {
    if [ -n "$1" ] && [ -n "$2" ]; then echo "dual"
    elif [ -n "$2" ]; then echo "v6only"
    elif [ -n "$1" ]; then echo "v4only"
    else echo "none"; fi
}

addr_family_label() {
    case "$(addr_family_code "$1" "$2")" in
        dual)   echo "双栈 (IPv4 + IPv6)" ;;
        v6only) echo "纯 IPv6 (无公网 IPv4)" ;;
        v4only) echo "仅 IPv4 (无公网 IPv6)" ;;
        *)      echo "未检测到公网地址" ;;
    esac
}

# URL host 格式: IPv6 字面量加方括号, IPv4/域名原样, 已带括号不重复
url_host_for_ip() {
    case "$1" in
        "") echo "" ;;
        \[*\]) echo "$1" ;;
        *:*) echo "[$1]" ;;
        *) echo "$1" ;;
    esac
}

# 出站策略与地址族对齐: 所选地址族不存在时自动切到可用族, 双栈原样
# $1=策略 $2=公网IPv4 $3=公网IPv6
normalize_outbound_strategy() {
    local strat="${1:-prefer_ipv4}"
    if [ -z "$2" ] && [ -n "$3" ]; then
        case "$strat" in prefer_ipv4|ipv4_only) strat="prefer_ipv6" ;; esac
    elif [ -n "$2" ] && [ -z "$3" ] && [ "$strat" = "prefer_ipv6" ]; then
        strat="prefer_ipv4"
    fi
    echo "$strat"
}

# cloudflared edge 地址族: 无公网 IPv4 且有 IPv6 时走 6, 其余保持 4
argo_edge_ip_version() {
    if [ -z "$1" ] && [ -n "$2" ]; then echo "6"; else echo "4"; fi
}

# IP 证书订阅跳过原因 ($1=VPS_MODE $2=公网IPv4); 可申请时输出空
sub_https_skip_reason() {
    if [ "$1" = "2" ]; then
        echo "NAT 模式 80 端口通常不可达"
    elif [ -z "$2" ]; then
        echo "无公网 IPv4 (IP 证书当前仅支持 IPv4)"
    fi
}

# ------------------------------------------------------------------------------
# 纯 Python 终端 ASCII 二维码工具（零外部依赖，免公网明文 HTTP 订阅即可扫码）
# ------------------------------------------------------------------------------
write_qr_tool() {
    mkdir -p "$WORK_DIR"
    cat > "${WORK_DIR}/qr_term.py" <<'EOF'
#!/usr/bin/env python3
import sys

VER_L = {
    1:  (19,  7,  1, 19, 0, 0),
    2:  (34,  10, 1, 34, 0, 0),
    3:  (55,  15, 1, 55, 0, 0),
    4:  (80,  20, 1, 80, 0, 0),
    5:  (108, 26, 1, 108, 0, 0),
    6:  (136, 18, 2, 68, 0, 0),
    7:  (156, 20, 2, 78, 0, 0),
    8:  (194, 24, 2, 97, 0, 0),
    9:  (232, 30, 2, 116, 0, 0),
    10: (274, 18, 2, 68, 2, 69),
    11: (324, 20, 4, 81, 0, 0),
    12: (370, 24, 2, 92, 2, 93),
    13: (428, 26, 4, 107, 0, 0),
    14: (461, 30, 3, 115, 1, 116),
    15: (523, 22, 5, 87, 1, 88),
}

ALIGN_POS = {
    1: [], 2: [6, 18], 3: [6, 22], 4: [6, 26], 5: [6, 30], 6: [6, 34],
    7: [6, 22, 38], 8: [6, 24, 42], 9: [6, 26, 46], 10: [6, 28, 50],
    11: [6, 30, 54], 12: [6, 32, 58], 13: [6, 34, 62],
    14: [6, 26, 46, 66], 15: [6, 26, 48, 70],
}

GF_EXP = [0] * 512
GF_LOG = [0] * 256
_x = 1
for _i in range(255):
    GF_EXP[_i] = _x
    GF_LOG[_x] = _i
    _x <<= 1
    if _x & 0x100:
        _x ^= 0x11D
for _i in range(255, 512):
    GF_EXP[_i] = GF_EXP[_i - 255]

def gf_mul(a, b):
    return 0 if (a == 0 or b == 0) else GF_EXP[GF_LOG[a] + GF_LOG[b]]

def rs_gen_poly(nsym):
    g = [1]
    for i in range(nsym):
        ng = [0] * (len(g) + 1)
        a = GF_EXP[i]
        for j, c in enumerate(g):
            ng[j] ^= c
            ng[j + 1] ^= gf_mul(c, a)
        g = ng
    return g

def rs_encode(data, nsym):
    gen = rs_gen_poly(nsym)
    res = list(data) + [0] * nsym
    for i in range(len(data)):
        coef = res[i]
        if coef != 0:
            for j in range(1, len(gen)):
                res[i + j] ^= gf_mul(gen[j], coef)
    return res[len(data):]

def bch_format_bits(ec_bits, mask):
    d = (ec_bits << 3) | mask
    r = d << 10
    for i in range(14, 9, -1):
        if (r >> i) & 1:
            r ^= 0x537 << (i - 10)
    return ((d << 10) | r) ^ 0x5412

def bch_version_bits(ver):
    r = ver << 12
    for i in range(17, 11, -1):
        if (r >> i) & 1:
            r ^= 0x1F25 << (i - 12)
    return (ver << 12) | r

def make_qr_matrix(text):
    raw = text.encode("utf-8")
    n = len(raw)
    ver = None
    for v in range(1, 16):
        cap = VER_L[v][0]
        header_bits = 4 + (8 if v <= 9 else 16)
        if header_bits + n * 8 <= cap * 8:
            ver = v
            break
    if ver is None:
        raise ValueError("链接过长，超出终端二维码容量上限")

    total_dc, ec_len, g1_blk, g1_dc, g2_blk, g2_dc = VER_L[ver]
    bits = []
    def push(val, cnt):
        for i in range(cnt - 1, -1, -1):
            bits.append((val >> i) & 1)

    push(0b0100, 4)
    push(n, 8 if ver <= 9 else 16)
    for b in raw:
        push(b, 8)
    term = min(4, total_dc * 8 - len(bits))
    push(0, term)
    while len(bits) % 8 != 0:
        bits.append(0)
    codewords = []
    for i in range(0, len(bits), 8):
        v_byte = 0
        for b in bits[i:i + 8]:
            v_byte = (v_byte << 1) | b
        codewords.append(v_byte)
    pad_bytes = [0xEC, 0x11]
    pi = 0
    while len(codewords) < total_dc:
        codewords.append(pad_bytes[pi])
        pi ^= 1

    blocks, ec_blocks = [], []
    pos = 0
    for _ in range(g1_blk):
        blk = codewords[pos:pos + g1_dc]
        pos += g1_dc
        blocks.append(blk)
        ec_blocks.append(rs_encode(blk, ec_len))
    for _ in range(g2_blk):
        blk = codewords[pos:pos + g2_dc]
        pos += g2_dc
        blocks.append(blk)
        ec_blocks.append(rs_encode(blk, ec_len))

    interleaved = []
    max_dc = max(len(b) for b in blocks)
    for i in range(max_dc):
        for b in blocks:
            if i < len(b):
                interleaved.append(b[i])
    for i in range(ec_len):
        for eb in ec_blocks:
            interleaved.append(eb[i])

    size = ver * 4 + 17
    mat = [[0] * size for _ in range(size)]
    func = [[False] * size for _ in range(size)]

    def set_func(r, c, val):
        mat[r][c] = 1 if val else 0
        func[r][c] = True

    def draw_finder(r0, c0):
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                r, c = r0 + dr, c0 + dc
                if 0 <= r < size and 0 <= c < size:
                    in_outer = 0 <= dr <= 6 and 0 <= dc <= 6
                    on_border = dr in (0, 6) or dc in (0, 6)
                    in_center = 2 <= dr <= 4 and 2 <= dc <= 4
                    set_func(r, c, in_outer and (on_border or in_center))

    draw_finder(0, 0)
    draw_finder(0, size - 7)
    draw_finder(size - 7, 0)

    for i in range(8, size - 8):
        set_func(6, i, i % 2 == 0)
        set_func(i, 6, i % 2 == 0)

    apos = ALIGN_POS[ver]
    for r0 in apos:
        for c0 in apos:
            if (r0 == apos[0] and c0 == apos[0]) or (r0 == apos[0] and c0 == apos[-1]) or (r0 == apos[-1] and c0 == apos[0]):
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    d = max(abs(dr), abs(dc))
                    set_func(r0 + dr, c0 + dc, d != 1)

    for i in range(9):
        if i != 6:
            func[8][i] = True
            func[i][8] = True
    for i in range(8):
        func[8][size - 1 - i] = True
        func[size - 1 - i][8] = True
    set_func(size - 8, 8, 1)

    if ver >= 7:
        vbits = bch_version_bits(ver)
        for i in range(18):
            bit = (vbits >> i) & 1
            r = i // 3
            c = size - 11 + (i % 3)
            set_func(r, c, bit)
            set_func(c, r, bit)

    data_bits = []
    for cw in interleaved:
        for i in range(7, -1, -1):
            data_bits.append((cw >> i) & 1)

    bit_idx = 0
    up = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if up else range(size)
        for row in rows:
            for dc in (0, -1):
                c = col + dc
                if not func[row][c]:
                    mat[row][c] = data_bits[bit_idx] if bit_idx < len(data_bits) else 0
                    bit_idx += 1
        col -= 2
        up = not up

    def mask_cond(m, r, c):
        if m == 0: return (r + c) % 2 == 0
        if m == 1: return r % 2 == 0
        if m == 2: return c % 3 == 0
        if m == 3: return (r + c) % 3 == 0
        if m == 4: return ((r // 2) + (c // 3)) % 2 == 0
        if m == 5: return ((r * c) % 2) + ((r * c) % 3) == 0
        if m == 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0
        return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0

    def apply_format(grid, m):
        fb = bch_format_bits(0b01, m)
        for i in range(6):
            grid[8][i] = (fb >> (14 - i)) & 1
        grid[8][7] = (fb >> 8) & 1
        grid[8][8] = (fb >> 7) & 1
        grid[7][8] = (fb >> 6) & 1
        for i in range(6):
            grid[5 - i][8] = (fb >> (5 - i)) & 1
        for i in range(8):
            grid[8][size - 1 - i] = (fb >> i) & 1
        for i in range(7):
            grid[size - 1 - i][8] = (fb >> (14 - i)) & 1

    def penalty(grid):
        score = 0
        for r in range(size):
            run = 1
            for c in range(1, size):
                if grid[r][c] == grid[r][c - 1]:
                    run += 1
                else:
                    if run >= 5: score += run - 2
                    run = 1
            if run >= 5: score += run - 2
        for c in range(size):
            run = 1
            for r in range(1, size):
                if grid[r][c] == grid[r - 1][c]:
                    run += 1
                else:
                    if run >= 5: score += run - 2
                    run = 1
            if run >= 5: score += run - 2
        for r in range(size - 1):
            for c in range(size - 1):
                v = grid[r][c]
                if v == grid[r][c + 1] == grid[r + 1][c] == grid[r + 1][c + 1]:
                    score += 3
        p1 = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0]
        p2 = [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1]
        for r in range(size):
            row = grid[r]
            for c in range(size - 10):
                seg = row[c:c + 11]
                if seg == p1 or seg == p2:
                    score += 40
        for c in range(size):
            col_arr = [grid[r][c] for r in range(size)]
            for r in range(size - 10):
                seg = col_arr[r:r + 11]
                if seg == p1 or seg == p2:
                    score += 40
        dark = sum(sum(row) for row in grid)
        ratio = abs(dark * 100 // (size * size) - 50) // 5
        score += ratio * 10
        return score

    best_grid = None
    best_score = 10**9
    for m in range(8):
        g = [row[:] for row in mat]
        for r in range(size):
            for c in range(size):
                if not func[r][c] and mask_cond(m, r, c):
                    g[r][c] ^= 1
        apply_format(g, m)
        sc = penalty(g)
        if sc < best_score:
            best_score = sc
            best_grid = g
    return best_grid

def render_terminal(grid, border=2):
    size = len(grid)
    full_w = size + border * 2
    padded = [[0] * full_w for _ in range(border)]
    for row in grid:
        padded.append([0] * border + row + [0] * border)
    for _ in range(border):
        padded.append([0] * full_w)
    if len(padded) % 2 == 1:
        padded.append([0] * full_w)

    lines = []
    for r in range(0, len(padded), 2):
        chars = []
        for t, b in zip(padded[r], padded[r + 1]):
            if t == 1 and b == 1: chars.append("█")
            elif t == 1 and b == 0: chars.append("▀")
            elif t == 0 and b == 1: chars.append("▄")
            else: chars.append(" ")
        lines.append("  \033[47;30m" + "".join(chars) + "\033[0m")
    return "\n".join(lines)

if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(1)
    print(render_terminal(make_qr_matrix(sys.argv[1])))
EOF
    chmod +x "${WORK_DIR}/qr_term.py"
}

cmd_qr() {
    if [ ! -s "${WORK_DIR}/nodes.txt" ]; then
        echo -e "${RED}暂无可用节点链接，请先运行 nyx install 完成部署。${NC}"
        return 1
    fi
    [ ! -x "${WORK_DIR}/qr_term.py" ] && write_qr_tool

    local idx=0
    local lines=()
    panel_top "终端安全扫码导入 (无需开启公网 HTTP 订阅)"
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        idx=$((idx + 1))
        lines+=("$line")
        local proto="${line%%://*}"
        local label=""
        if [[ "$proto" == "vmess" ]]; then
            label=$(python3 -c 'import base64,json,sys; d=json.loads(base64.b64decode(sys.argv[1]).decode()); print(d.get("ps","vmess"))' "${line#vmess://}" 2>/dev/null || echo "vmess")
        elif [[ "$line" == *"#"* ]]; then
            label="${line##*#}"
        else
            label="$proto"
        fi
        printf "${DIM}│${NC}  ${YELLOW}%2d.${NC} ${CYAN}%-10s${NC} %s\n" "$idx" "[$proto]" "$label"
    done < "${WORK_DIR}/nodes.txt"
    panel_bottom

    [ $idx -eq 0 ] && return 1
    local pick=""
    prompt_read "请输入要生成二维码的节点编号 [1-${idx}] (默认 1，输入 0 返回): " pick
    pick="${pick:-1}"
    [ "$pick" = "0" ] && return 0
    if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "$idx" ]; then
        local target_uri="${lines[$((pick - 1))]}"
        echo ""
        python3 "${WORK_DIR}/qr_term.py" "$target_uri"
        echo -e "${GREEN}提示：使用 Shadowrocket / v2rayNG / Karing / FlClash 直接扫描上方二维码即可导入。${NC}"
    else
        echo -e "${RED}编号无效。${NC}"
    fi
}

# ------------------------------------------------------------------------------
# Reality 伪装域名 (SNI) 优选（已剔除高频公共靶点）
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
    "www.ibm.com",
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
    print("\033[0;36m正在并发检测 30 个全球优质独立大站 (TLS1.3 + H2 + 实时握手延迟)...\033[0m", flush=True)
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
        echo -e "\n${CYAN}--- Nyx Reality 伪装域名 (SNI) 优选 ---${NC}"
        echo -e "  ${GREEN}1.${NC} 全球高质独立大站并发体检优选 ${DIM}(推荐，3秒测出最低延迟 TLS1.3+H2+X25519 站点)${NC}"
        echo -e "  ${YELLOW}2.${NC} 本机同网段 /24 邻居扫描 ${DIM}(搜寻同机房冷门域名，默认不扫)${NC}"
        echo -e "     ${YELLOW}注意：扫描同网段邻居 IP 可能触发云厂商滥用投诉或封禁，仅在确认厂商政策允许时使用。${NC}"
        echo -e "  ${YELLOW}3.${NC} 手动输入自定义域名 ${DIM}(自动执行 4 重合规体检)${NC}"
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
                echo -e "${YELLOW}警告：/24 邻居扫描会向同网段约 254 个 IP 发起连接探测，可能被云厂商判定为端口扫描并收到滥用投诉，严重时封禁实例。${NC}"
                local scan_confirm=""
                prompt_read "确认厂商政策允许并继续扫描? [y/N] (默认 N): " scan_confirm
                if [[ ! "${scan_confirm:-N}" =~ ^[Yy]$ ]]; then
                    echo -e "${DIM}已取消扫描，请改选其他方式。${NC}"
                    continue
                fi
                if [ -z "$srv_ip" ]; then
                    echo -e "${RED}未检测到本机公网 IPv4，无法扫描 /24 网段，请改选方式 1。${NC}"
                    continue
                fi
                rm -f "$res_json"
                python3 "${WORK_DIR}/sni_scanner.py" --mode subnet --ip "$srv_ip" --top 8 --out "$res_json"
                ;;
            3)
                local custom_dom=""
                prompt_read "请输入要检测的域名 (如 swdist.apple.com): " custom_dom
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
    if [ "$(nyx_setting_get REALITY_OWN_ENABLED)" = "1" ]; then
        echo -e "${YELLOW}提示：当前为 Reality 自有域名伪装模式, 热更换借用 SNI 会与本机静态站目标不一致, 已跳过。${NC}"
        echo -e "${DIM}如需改回借用 SNI: REALITY_DOMAIN=none 重新部署。${NC}"
        return 1
    fi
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

# YAML 全链路同步热更新 (clash.yaml + clash-legacy.yaml + clash-naive.yaml)
for yname in ("clash.yaml", "clash-legacy.yaml", "clash-naive.yaml"):
    ypath = os.path.join(work_dir, yname)
    if os.path.isfile(ypath):
        with open(ypath, "r", encoding="utf-8") as f:
            content = f.read()
        blocks = re.split(r"(?=\n  - name: )", content)
        updated = []
        for blk in blocks:
            if "reality-opts:" in blk:
                blk = re.sub(r"(?m)^(\s*servername:\s*).*$", rf"\1{new_sni}", blk)
            updated.append(blk)
        with open(ypath, "w", encoding="utf-8") as f:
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
        for fname in nodes.txt sub.txt clash.yaml clash-legacy.yaml clash-naive.yaml surge.conf; do
            [ -f "${WORK_DIR}/${fname}" ] && cp -f "${WORK_DIR}/${fname}" "${WEB_ROOT}/${sub_token}/" 2>/dev/null || true
        done
    fi

    has_systemd && systemctl restart nyx-singbox.service >/dev/null 2>&1 || true
    echo -e "${GREEN}✔ Reality 伪装域名已热更换为 [${new_sni}]，Sing-box 已平滑重启，双 YAML 订阅均已同步！${NC}"
    echo -e "${DIM}提示：可通过 nyx qr 扫码更新单节点，或执行 nyx sub-on 临时开启订阅刷新。${NC}"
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

# --- 安装标记与 sysctl 快照 (v1.0.3 M2: 卸载精确清理) ---
manifest_set() {
    mkdir -p "$CONF_DIR"
    touch "${CONF_DIR}/install-manifest.env"
    grep -v "^$1=" "${CONF_DIR}/install-manifest.env" > "${CONF_DIR}/install-manifest.env.tmp" 2>/dev/null || true
    echo "$1=$2" >> "${CONF_DIR}/install-manifest.env.tmp"
    mv -f "${CONF_DIR}/install-manifest.env.tmp" "${CONF_DIR}/install-manifest.env"
    chmod 600 "${CONF_DIR}/install-manifest.env"
}
manifest_get() {
    [ -f "${CONF_DIR}/install-manifest.env" ] || return 0
    grep "^$1=" "${CONF_DIR}/install-manifest.env" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '\r\n'
}

# 防火墙变更审计日志: 时间戳 + 操作 + 规则, 追加写入, 失败静默不阻断部署
audit_log() {
    mkdir -p "$CONF_DIR" 2>/dev/null || return 0
    printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null)" "$*" >> "${CONF_DIR}/audit.log" 2>/dev/null || true
    chmod 600 "${CONF_DIR}/audit.log" 2>/dev/null || true
}

NYX_SYSCTL_KEYS="net.core.default_qdisc net.ipv4.tcp_congestion_control net.ipv4.tcp_fastopen net.core.rmem_default net.core.wmem_default net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.ipv4.udp_rmem_min net.ipv4.udp_wmem_min net.core.netdev_max_backlog net.core.somaxconn net.ipv4.tcp_max_syn_backlog net.ipv4.tcp_mtu_probing net.ipv4.tcp_slow_start_after_idle"

snapshot_sysctl() {
    # 仅首次快照 (已有快照说明此前已调优, 保留最初原值)
    [ -f "${CONF_DIR}/sysctl-backup.env" ] && return 0
    mkdir -p "$CONF_DIR"
    local k v
    : > "${CONF_DIR}/sysctl-backup.env.tmp"
    for k in $NYX_SYSCTL_KEYS; do
        v=$(sysctl -n "$k" 2>/dev/null | tr '\t' ' ' | sed 's/  */ /g')
        [ -n "$v" ] && echo "${k}=${v}" >> "${CONF_DIR}/sysctl-backup.env.tmp"
    done
    mv -f "${CONF_DIR}/sysctl-backup.env.tmp" "${CONF_DIR}/sysctl-backup.env"
    chmod 600 "${CONF_DIR}/sysctl-backup.env"
}

restore_sysctl() {
    # 返回 0=已按快照还原 1=无快照
    [ -f "${CONF_DIR}/sysctl-backup.env" ] || return 1
    local line k v
    while IFS= read -r line; do
        k="${line%%=*}"; v="${line#*=}"
        [ -n "$k" ] && [ -n "$v" ] && sysctl -w "${k}=${v}" >/dev/null 2>&1 || true
    done < "${CONF_DIR}/sysctl-backup.env"
    return 0
}

# --- 部署前体检 (v1.0.5: 只读检测, 输出摘要与低配建议, 不阻断部署) ---
# 检测路径可注入 (NYX_MEMINFO_FILE 等), 供 tests/ 以 fixture 覆盖各分支。
preflight_mem_mb() {
    # $1=meminfo 路径 (默认 /proc/meminfo); 输出总内存 MB, 读不到输出 0
    local v
    v=$(awk '/^MemTotal:/ {print int($2/1024); found=1; exit} END {if (!found) print 0}' \
        "${1:-${NYX_MEMINFO_FILE:-/proc/meminfo}}" 2>/dev/null || true)
    case "$v" in ''|*[!0-9]*) echo 0 ;; *) echo "$v" ;; esac
}

preflight_cpu_cores() {
    # $1=cpuinfo 路径 (默认 /proc/cpuinfo); 输出核数, 读不到输出 0
    local n
    n=$(grep -c '^processor' "${1:-${NYX_CPUINFO_FILE:-/proc/cpuinfo}}" 2>/dev/null || true)
    case "$n" in ''|*[!0-9]*) echo 0 ;; *) echo "$n" ;; esac
}

preflight_disk_mb() {
    # $1=检测路径 (默认 /); 输出可用空间 MB, 读不到输出 0
    local avail_kb
    avail_kb=$(df -Pk "${1:-${NYX_DISK_PATH:-/}}" 2>/dev/null | awk 'NR==2 {print $4}')
    case "$avail_kb" in ''|*[!0-9]*) echo 0 ;; *) echo $((avail_kb / 1024)) ;; esac
}

preflight_kernel_lt_4_9() {
    # $1=内核版本串 (如 4.4.0-210-generic); <4.9 返回 0, 无法解析返回 1 (不误报)
    local major minor rest
    major="${1%%.*}"; rest="${1#*.}"; minor="${rest%%.*}"
    minor="${minor%%[!0-9]*}"
    case "$major" in ''|*[!0-9]*) return 1 ;; esac
    case "$minor" in ''|*[!0-9]*) return 1 ;; esac
    [ "$major" -lt 4 ] && return 0
    [ "$major" -eq 4 ] && [ "$minor" -lt 9 ] && return 0
    return 1
}

preflight_advice() {
    # 纯函数: $1=内存MB $2=磁盘可用MB $3=内核版本; 逐行输出建议, 无建议无输出
    # 未知值 (0/空) 不触发对应建议, 避免误报
    local mem_mb="$1" disk_mb="$2" kernel="$3"
    case "$mem_mb" in ''|*[!0-9]*) mem_mb=0 ;; esac
    case "$disk_mb" in ''|*[!0-9]*) disk_mb=0 ;; esac
    if [ "$mem_mb" -gt 0 ] && [ "$mem_mb" -le 512 ]; then
        echo "内存 ${mem_mb}MB (≤512MB): 建议选方案 A 纯 TCP 组合, 常驻占用较低"
    fi
    if [ "$disk_mb" -gt 0 ] && [ "$disk_mb" -lt 500 ]; then
        echo "磁盘可用 ${disk_mb}MB (<500MB): 空间偏紧, 部署前建议清理日志与旧文件"
    fi
    if [ -n "$kernel" ] && preflight_kernel_lt_4_9 "$kernel"; then
        echo "内核 ${kernel} (<4.9): BBR 不可用, 网络调优将跳过 BBR 项, 其余照常"
    fi
    return 0
}

preflight_check() {
    # 只读体检: 一行摘要 + 低配建议; 任何检测失败只降级为未知, 不阻断部署
    [ "${NYX_SKIP_PREFLIGHT:-0}" = "1" ] && return 0
    local mem_mb cpu_cores disk_mb kernel advice
    mem_mb=$(preflight_mem_mb)
    cpu_cores=$(preflight_cpu_cores)
    disk_mb=$(preflight_disk_mb)
    kernel="${NYX_KERNEL_RELEASE:-$(uname -r 2>/dev/null || echo '')}"
    echo -e "  ${CYAN}部署前体检:${NC} 内存 ${mem_mb:-0}MB · CPU ${cpu_cores:-0} 核 · 磁盘可用 ${disk_mb:-0}MB · 内核 ${kernel:-未知}"
    advice=$(preflight_advice "$mem_mb" "$disk_mb" "$kernel")
    if [ -n "$advice" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && echo -e "  ${YELLOW}提示:${NC} $line"
        done <<EOF
$advice
EOF
    fi
    return 0
}

# --- BBR 支持检测 (v1.0.5: 不支持时跳过 BBR 项, 其余调优照常) ---
bbr_supported() {
    # $1=available_congestion_control 路径; 含 bbr 返回 0
    local avail
    avail=$(cat "${1:-${NYX_TCP_AVAIL_CC_FILE:-/proc/sys/net/ipv4/tcp_available_congestion_control}}" 2>/dev/null || echo "")
    case " $avail " in *" bbr "*) return 0 ;; *) return 1 ;; esac
}

current_congestion_control() {
    # 输出当前拥塞控制算法, 读不到输出空
    cat "${NYX_TCP_CC_FILE:-/proc/sys/net/ipv4/tcp_congestion_control}" 2>/dev/null | tr -d ' \t\r\n'
}

optimize_network() {
    local enable_tfo="$1"
    show_progress 12 "正在应用常规 VPS 线路内核调优 (BBR+FQ+自适应缓冲+MTU探测)..."

    modprobe tcp_bbr >/dev/null 2>&1 || true
    ulimit -n 1048576 >/dev/null 2>&1 || true

    # modprobe 后复查可用算法: 不含 bbr (旧内核/容器受限) 则跳过 BBR 项
    local bbr_ok=0
    if bbr_supported; then
        bbr_ok=1
    else
        echo -e "\n  ${YELLOW}提示:${NC} 当前内核不支持 BBR, 已跳过 BBR 项, 其余网络调优照常应用"
    fi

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

    local cc_line=""
    [ "$bbr_ok" = "1" ] && cc_line="net.ipv4.tcp_congestion_control = bbr"

    # NYX_OPT_NET_FORCE=1 仅供 tests/ 在沙盒中走写入分支 (SYSCTL_CONF 指向临时文件)
    if { [ -w /etc ] && [ -w /proc/sys ]; } || [ "${NYX_OPT_NET_FORCE:-0}" = "1" ]; then
        snapshot_sysctl
        mkdir -p "$(dirname "$SYSCTL_CONF")" >/dev/null 2>&1
        cat > "$SYSCTL_CONF" <<EOF
# === Nyx v${NYX_VERSION} Standard Linux VPS Average-Route & 4K Streaming Optimization ===
net.core.default_qdisc = fq
${cc_line}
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

        # 应用后校验实际生效算法并报告 (成功/降级), 不因校验失败阻断部署
        local cur_cc
        cur_cc=$(current_congestion_control)
        if [ "$bbr_ok" = "1" ] && [ "$cur_cc" = "bbr" ]; then
            echo -e "  ${GREEN}网络调优已应用:${NC} 当前拥塞控制 bbr (BBR 已生效)"
        elif [ "$bbr_ok" = "1" ]; then
            echo -e "  ${YELLOW}网络调优降级:${NC} BBR 未生效, 当前拥塞控制 ${cur_cc:-未知}, 其余调优已应用"
        else
            echo -e "  ${YELLOW}网络调优已应用 (无 BBR):${NC} 当前拥塞控制 ${cur_cc:-未知}"
        fi
    fi
}

# ------------------------------------------------------------------------------
# 防火墙与 Hysteria2 端口跳跃管理（全部记录，卸载时按台账回滚并校验）
# ------------------------------------------------------------------------------
# 防火墙后端检测与规则增删 (ufw/firewalld/iptables/ip6tables 四处共用)
fw_ufw_active() {
    command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"
}
fw_firewalld_active() {
    command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null
}
# $1=ufw 规格 $2=firewalld 规格 (两者区间写法不同)
fw_allow_port() {
    if fw_ufw_active; then ufw allow "$1" >/dev/null 2>&1 || true; fi
    if fw_firewalld_active; then
        firewall-cmd --zone=public --add-port="$2" >/dev/null 2>&1 || true
        firewall-cmd --zone=public --permanent --add-port="$2" >/dev/null 2>&1 || true
    fi
}
fw_remove_port() {
    if fw_ufw_active; then ufw delete allow "$1" >/dev/null 2>&1 || true; fi
    if fw_firewalld_active; then
        firewall-cmd --zone=public --remove-port="$2" >/dev/null 2>&1 || true
        firewall-cmd --zone=public --permanent --remove-port="$2" >/dev/null 2>&1 || true
    fi
}
# $1=iptables/ip6tables $2=-I 或 -A, 其余为规则参数; 已存在则跳过
fw_ensure_rule() {
    local cmd="$1" mode="$2" pre=""; shift 2
    if [ "${1:-}" = "-t" ]; then pre="-t $2"; shift 2; fi
    command -v "$cmd" >/dev/null 2>&1 || return 0
    # shellcheck disable=SC2086
    "$cmd" $pre -C "$@" 2>/dev/null || "$cmd" $pre "$mode" "$@" >/dev/null 2>&1 || true
}
# $1=iptables/ip6tables, 其余为规则参数; 循环删除至不存在, 删除失败返回 1
fw_delete_rule() {
    local cmd="$1" pre=""; shift
    if [ "${1:-}" = "-t" ]; then pre="-t $2"; shift 2; fi
    command -v "$cmd" >/dev/null 2>&1 || return 0
    # shellcheck disable=SC2086
    while "$cmd" $pre -C "$@" 2>/dev/null; do
        "$cmd" $pre -D "$@" >/dev/null 2>&1 || return 1
    done
}

open_firewall_port() {
    local port="$1"
    local proto="${2:-both}"
    mkdir -p "$CONF_DIR"
    touch "${CONF_DIR}/opened_ports.list"

    local protos=()
    if [ "$proto" = "both" ]; then protos=("tcp" "udp"); else protos=("$proto"); fi

    for p in "${protos[@]}"; do
        grep -qx "${port}/${p}" "${CONF_DIR}/opened_ports.list" || echo "${port}/${p}" >> "${CONF_DIR}/opened_ports.list"
        audit_log "fw-open ${port}/${p}"

        fw_allow_port "${port}/${p}" "${port}/${p}"
        fw_ensure_rule iptables -I INPUT -p "$p" --dport "$port" -j ACCEPT
        fw_ensure_rule ip6tables -I INPUT -p "$p" --dport "$port" -j ACCEPT
    done
}

close_firewall_port() {
    local port="$1"
    local p="$2"
    audit_log "fw-close ${port}/${p}"
    fw_remove_port "${port}/${p}" "${port}/${p}"
    local rc=0 cmd
    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        fw_delete_rule "$cmd" INPUT -p "$p" --dport "$port" -j ACCEPT || rc=1
        "$cmd" -C INPUT -p "$p" --dport "$port" -j ACCEPT 2>/dev/null && rc=1
    done
    return $rc
}

setup_hy2_port_hopping() {
    local start_p="$1"
    local end_p="$2"
    local target_p="$3"
    mkdir -p "$CONF_DIR"
    echo "${start_p}:${end_p}:${target_p}" > "${CONF_DIR}/hy2_hop.conf"
    audit_log "fw-hop-open ${start_p}:${end_p}/udp -> ${target_p}"

    fw_allow_port "${start_p}:${end_p}/udp" "${start_p}-${end_p}/udp"
    local cmd
    for cmd in iptables ip6tables; do
        fw_ensure_rule "$cmd" -I INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT
        fw_ensure_rule "$cmd" -A -t nat PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}"
    done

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
Restart=on-failure
RestartSec=3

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
            fw_remove_port "${start_p}:${end_p}/udp" "${start_p}-${end_p}/udp"
            local cmd
            for cmd in iptables ip6tables; do
                fw_delete_rule "$cmd" -t nat PREROUTING -p udp --dport "${start_p}:${end_p}" -j REDIRECT --to-ports "${target_p}" || true
                fw_delete_rule "$cmd" INPUT -p udp --dport "${start_p}:${end_p}" -j ACCEPT || true
            done
        fi
        audit_log "fw-hop-close ${start_p}:${end_p}/udp -> ${target_p}"
        rm -f "${CONF_DIR}/hy2_hop.conf" "${WORK_DIR}/restore_hop.sh"
    fi
}

NYX_FW_ROLLBACK_FAILED=""
rollback_all_firewall_ports() {
    rollback_hy2_port_hopping
    NYX_FW_ROLLBACK_FAILED=""
    if [ -f "${CONF_DIR}/opened_ports.list" ]; then
        while IFS='/' read -r port proto; do
            if [[ "$port" =~ ^[0-9]+$ ]] && [[ "$proto" =~ ^(tcp|udp)$ ]]; then
                close_firewall_port "$port" "$proto" || NYX_FW_ROLLBACK_FAILED="${NYX_FW_ROLLBACK_FAILED} ${port}/${proto}"
            fi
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

save_port_env() {
    local key="$1"
    local val="$2"
    mkdir -p "$CONF_DIR"
    local env_file="${CONF_DIR}/ports.env"
    touch "$env_file"
    grep -v "^${key}=" "$env_file" > "${env_file}.tmp" 2>/dev/null || true
    echo "${key}=${val}" >> "${env_file}.tmp"
    mv -f "${env_file}.tmp" "$env_file"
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
            save_port_env "$key" "$p"
            echo "$p"
            return 0
        fi
        tries=$((tries+1))
    done
    local fallback_p=$((min_p + tries))
    save_port_env "$key" "$fallback_p"
    echo "$fallback_p"
}

# 指定订阅端口解析: SUB_PORT 与 SUB_HTTPS 正交, 可组合 HTTPS + 指定端口。
# NAT 模式 NAT_SUB_PORT 与 SUB_PORT 同义: 双设不一致明确报错, 不自动避让。
# 指定端口与已分配协议端口 (含 Reality 443) 或本机监听冲突时明确报错中止,
# 不静默换端口; 未设时走原随机分配/沿用已保存路径, 行为不变。
# 成功输出端口号; 失败输出原因到 stderr 并返回 1。
resolve_sub_port() {
    local want="${SUB_PORT_INPUT:-}" nat="${NAT_SUB_PORT:-}"
    if [ -n "$want" ] && [ -n "$nat" ] && [ "$want" != "$nat" ]; then
        echo "SUB_PORT=${want} 与 NAT_SUB_PORT=${nat} 不一致: 两者同义, 请只设其一或设为相同值" >&2
        return 1
    fi
    [ -z "$want" ] && want="$nat"
    # 非 NAT 模式下 NAT_SUB_PORT 单独设置不生效 (保持原行为), 只认 SUB_PORT
    if [ "${VPS_MODE:-}" != "2" ] && [ -z "${SUB_PORT_INPUT:-}" ]; then
        want=""
    fi
    if [ -z "$want" ]; then
        alloc_port "SUB_PORT" 25000 55000
        return 0
    fi
    if ! [[ "$want" =~ ^[0-9]+$ ]] || [ "$want" -lt 1 ] || [ "$want" -gt 65535 ]; then
        echo "SUB_PORT=${want} 不合法: 须为 1-65535 的整数" >&2
        return 1
    fi
    if [[ " ${USED_PORTS_IN_RUN} " == *" ${want} "* ]]; then
        echo "SUB_PORT=${want} 与已分配的协议端口冲突 (如 Reality 443): 请换一个端口, 或关闭 PREFER_443 后重试" >&2
        return 1
    fi
    # 本机已有其他服务监听该端口时报错; 旧订阅服务占用自身已保存端口不算冲突
    local saved=""
    [ -f "${CONF_DIR}/ports.env" ] && saved=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
    if [ "$want" != "$saved" ] && is_port_in_use "$want"; then
        echo "SUB_PORT=${want} 已被本机其他服务监听: 请换一个端口后重试" >&2
        return 1
    fi
    USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} ${want}"
    save_port_env "SUB_PORT" "$want"
    echo "$want"
}


# 所选协议计划沿用的已保存端口键 (ports.env); $1=排除键 (自身旧端口不算冲突)
planned_saved_port_keys() {
    local keys="" key out=""
    [ "${P_ARGO:-0}" = "1" ] && keys="$keys ARGO_ENTRY ARGO_VL ARGO_VM ARGO_TR"
    [ "${P_REALITY_VISION:-0}" = "1" ] && keys="$keys REALITY_VISION"
    [ "${P_ANYTLS:-0}" = "1" ] && keys="$keys ANYTLS"
    [ "${P_REALITY_GRPC:-0}" = "1" ] && keys="$keys REALITY_GRPC"
    [ "${P_HY2:-0}" = "1" ] && keys="$keys HYSTERIA2"
    [ "${P_TUIC:-0}" = "1" ] && keys="$keys TUIC"
    [ "${P_SS:-0}" = "1" ] && keys="$keys SHADOWSOCKS"
    [ "${P_SNELL:-0}" = "1" ] && keys="$keys SNELL"
    [ "${P_MIERU:-0}" = "1" ] && keys="$keys MIERU"
    [ "${P_SUDOKU:-0}" = "1" ] && keys="$keys SUDOKU"
    [ "${P_NAIVE:-0}" = "1" ] && keys="$keys NAIVE"
    [ $(( ${P_REALITY_VISION:-0} + ${P_REALITY_GRPC:-0} )) -gt 0 ] && keys="$keys REALITY_OWN_SITE"
    for key in $keys; do
        [ "$key" = "${1:-}" ] || out="$out $key"
    done
    echo "${out# }"
}

# $1 端口与所选协议已保存端口重合时输出占用键名 ($2=排除键), 否则返回 1
saved_port_owner() {
    [ -n "${1:-}" ] || return 1
    local env_file="${CONF_DIR}/ports.env" key saved
    [ -f "$env_file" ] || return 1
    for key in $(planned_saved_port_keys "${2:-}"); do
        saved=$(grep "^${key}=" "$env_file" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
        if [ "$1" = "$saved" ]; then
            echo "$key"
            return 0
        fi
    done
    return 1
}

# 指定订阅端口部署前校验: 在停旧服务/改配置之前完成, 冲突明确报错中止,
# 不改动现有节点。查计划分配 (PREFER_443 的 443、KEEP_CREDS 沿用的已保存
# 协议端口), 不只查当前监听 (旧服务停掉后监听检查会漏)。未指定端口直接通过。
# 失败输出原因到 stderr 并返回 1; 后段 resolve_sub_port 仍作兜底复检。
validate_sub_port_early() {
    local want="${SUB_PORT_INPUT:-}" nat="${NAT_SUB_PORT:-}"
    if [ -n "$want" ] && [ -n "$nat" ] && [ "$want" != "$nat" ]; then
        echo "SUB_PORT=${want} 与 NAT_SUB_PORT=${nat} 不一致: 两者同义, 请只设其一或设为相同值" >&2
        return 1
    fi
    [ -z "$want" ] && want="$nat"
    if [ "${VPS_MODE:-}" != "2" ] && [ -z "${SUB_PORT_INPUT:-}" ]; then
        want=""
    fi
    [ -z "$want" ] && return 0
    if ! [[ "$want" =~ ^[0-9]+$ ]] || [ "$want" -lt 1 ] || [ "$want" -gt 65535 ]; then
        echo "SUB_PORT=${want} 不合法: 须为 1-65535 的整数" >&2
        return 1
    fi
    # 计划分配冲突: PREFER_443 时 443 将分配给主力直连协议
    if [ "$want" = "443" ] && [ "${PREFER_443:-0}" = "1" ] \
        && [ $(( ${P_REALITY_VISION:-0} + ${P_ANYTLS:-0} + ${P_REALITY_GRPC:-0} )) -gt 0 ]; then
        echo "SUB_PORT=443 与已分配的协议端口冲突 (如 Reality 443): 请换一个端口, 或关闭 PREFER_443 后重试" >&2
        return 1
    fi
    # 计划分配冲突: KEEP_CREDS 沿用的已保存协议端口 (所选协议)
    local env_file="${CONF_DIR}/ports.env" owner=""
    if [ "${KEEP_CREDS:-1}" = "1" ] && owner=$(saved_port_owner "$want"); then
        echo "SUB_PORT=${want} 与已分配的协议端口冲突 (${owner} 沿用已保存端口): 请换一个端口后重试" >&2
        return 1
    fi
    # 本机其他服务监听: 自身已保存端口 (旧订阅/旧协议, 部署时会停) 不算冲突
    local own=""
    [ -f "$env_file" ] && own=$(cut -d= -f2 "$env_file" 2>/dev/null | tr -d '\r' | tr '\n' ' ')
    if [[ " ${own} " != *" ${want} "* ]] && is_port_in_use "$want"; then
        echo "SUB_PORT=${want} 已被本机其他服务监听: 请换一个端口后重试" >&2
        return 1
    fi
    return 0
}

# 指定 NaiveProxy 端口部署前校验: 与 SUB_PORT 同口径, 在停旧服务之前完成。
# Naive 走随机高位 (方案 B, Reality 占 443), 拒绝 443; 拒绝 80 保 ACME 续期。
validate_naive_port_early() {
    [ "${P_NAIVE:-0}" = "1" ] || return 0
    local want="${NAIVE_PORT_INPUT:-}"
    [ -z "$want" ] && return 0
    if ! [[ "$want" =~ ^[0-9]+$ ]]; then
        echo "NAIVE_PORT=${want} 不合法: 须为 1024-65535 的整数" >&2
        return 1
    fi
    if [ "$want" = "443" ]; then
        echo "NAIVE_PORT=443 不可用: NaiveProxy 走随机高位端口与 Reality 共存 (443 留给 Reality), 请换一个高位端口或留空随机分配" >&2
        return 1
    fi
    if [ "$want" = "80" ]; then
        echo "NAIVE_PORT=80 不可用: 80 端口留给 ACME 证书签发与续期, 请换一个高位端口或留空随机分配" >&2
        return 1
    fi
    if [ "$want" -lt 1024 ] || [ "$want" -gt 65535 ]; then
        echo "NAIVE_PORT=${want} 不合法: 须为 1024-65535 的整数" >&2
        return 1
    fi
    local sub_want="${SUB_PORT_INPUT:-}"
    if [ "${VPS_MODE:-}" = "2" ] && [ -z "$sub_want" ]; then
        sub_want="${NAT_SUB_PORT:-}"
    fi
    if [ -n "$sub_want" ] && [ "$want" = "$sub_want" ]; then
        echo "NAIVE_PORT=${want} 与 SUB_PORT=${sub_want} 冲突: 请换一个端口后重试" >&2
        return 1
    fi
    local env_file="${CONF_DIR}/ports.env" saved owner=""
    if [ "${KEEP_CREDS:-1}" = "1" ] && [ -f "$env_file" ]; then
        if owner=$(saved_port_owner "$want" NAIVE); then
            echo "NAIVE_PORT=${want} 与已分配的协议端口冲突 (${owner} 沿用已保存端口): 请换一个端口后重试" >&2
            return 1
        fi
        # 未显式指定 SUB_PORT 时订阅沿用已保存端口, 不得被 Naive 占走后静默换端口
        if [ -z "$sub_want" ]; then
            saved=$(grep "^SUB_PORT=" "$env_file" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
            if [ "$want" = "$saved" ]; then
                echo "NAIVE_PORT=${want} 与已保存的订阅端口冲突 (SUB_PORT 沿用 ${saved}): 请换一个端口后重试" >&2
                return 1
            fi
        fi
    fi
    local own=""
    [ -f "$env_file" ] && own=$(cut -d= -f2 "$env_file" 2>/dev/null | tr -d '\r' | tr '\n' ' ')
    if [[ " ${own} " != *" ${want} "* ]] && is_port_in_use "$want"; then
        echo "NAIVE_PORT=${want} 已被本机其他服务监听: 请换一个端口后重试" >&2
        return 1
    fi
    return 0
}

# 端口硬错误统一入口: AUTO 提问前与部署入口各调一次, 均在停旧服务之前
validate_ports_early() {
    validate_sub_port_early && validate_naive_port_early
}

# $1 端口是否与 ports.env 中其他键的已保存端口相同 (随机分配避让存量端口)
naive_port_saved_other() {
    saved_port_owner "$1" NAIVE >/dev/null && return 0
    local saved=""
    [ -f "${CONF_DIR}/ports.env" ] && saved=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
    [ "$1" = "$saved" ]
}

# NaiveProxy 端口解析: 显式指定校验落盘; 未显式随机高位/沿用已保存。
# 已保存端口为 80/443 或与存量端口重合时不沿用, 重新随机。成功输出端口号。
resolve_naive_port() {
    local want="${NAIVE_PORT_INPUT:-}"
    if [ -n "$want" ]; then
        validate_naive_port_early || return 1
        if [[ " ${USED_PORTS_IN_RUN} " == *" ${want} "* ]]; then
            echo "NAIVE_PORT=${want} 与已分配的协议端口冲突: 请换一个端口后重试" >&2
            return 1
        fi
        USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} ${want}"
        save_port_env "NAIVE" "$want"
        echo "$want"
        return 0
    fi
    local saved="" p tries=0
    [ -f "${CONF_DIR}/ports.env" ] && saved=$(grep "^NAIVE=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
    if [ "$saved" = "80" ] || [ "$saved" = "443" ] || naive_port_saved_other "$saved"; then
        p=$(KEEP_CREDS=0 alloc_port "NAIVE" 15000 58000)
    else
        p=$(alloc_port "NAIVE" 15000 58000)
    fi
    while naive_port_saved_other "$p" && [ $tries -lt 20 ]; do
        p=$(KEEP_CREDS=0 alloc_port "NAIVE" 15000 58000)
        tries=$((tries+1))
    done
    echo "$p"
}

# NaiveProxy 为唯一协议时无可用域名即空部署: 部署入口停旧服务前硬报错。
# 多协议时无域名只跳过 Naive (setup_naive_domain 明示), 不阻断其余协议。
validate_naive_only_early() {
    [ "${P_NAIVE:-0}" = "1" ] || return 0
    local total=$(( ${P_REALITY_VISION:-0} + ${P_HY2:-0} + ${P_ARGO:-0} + ${P_TUIC:-0} + ${P_ANYTLS:-0} + ${P_REALITY_GRPC:-0} + ${P_SNELL:-0} + ${P_MIERU:-0} + ${P_SUDOKU:-0} + ${P_SS:-0} + ${P_NAIVE:-0} ))
    [ "$total" -eq 1 ] || return 0
    if [ "${VPS_MODE:-}" = "2" ]; then
        echo "NaiveProxy 为唯一协议但 NAT 模式直连不可达, 部署将无节点可用: 请改选其他协议组合, 或在独立公网 IP VPS 上部署" >&2
        return 1
    fi
    local domain
    domain=$(resolve_naive_domain)
    if [ -z "$domain" ]; then
        echo "NaiveProxy 为唯一协议但未提供自有域名, 部署将无节点可用: 请设置 NAIVE_DOMAIN=你的域名 (已解析到本机) 后重试, 或改选其他协议组合" >&2
        return 1
    fi
    if ! valid_domain_name "$domain"; then
        echo "NaiveProxy 为唯一协议但域名格式无效: ${domain}; 请设置 NAIVE_DOMAIN=你的域名 (已解析到本机) 后重试" >&2
        return 1
    fi
    return 0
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

# --- Nyx 设置持久化与 Hy2 补强助手 (v1.0.3) ---
nyx_setting_get() {
    local key="$1"
    [ -f "${CONF_DIR}/settings.env" ] || return 0
    grep "^${key}=" "${CONF_DIR}/settings.env" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '\r\n'
}

nyx_setting_set() {
    local key="$1" val="$2"
    mkdir -p "$CONF_DIR"
    touch "${CONF_DIR}/settings.env"
    grep -v "^${key}=" "${CONF_DIR}/settings.env" > "${CONF_DIR}/settings.env.tmp" 2>/dev/null || true
    echo "${key}=${val}" >> "${CONF_DIR}/settings.env.tmp"
    mv -f "${CONF_DIR}/settings.env.tmp" "${CONF_DIR}/settings.env"
    chmod 600 "${CONF_DIR}/settings.env"
}

# 解析 salamander 开关: 显式变量 > 已保存设置 > 存量升级保持关 > 新装默认开
# 参数 $1: 部署前是否已有 creds.env (1/0)
resolve_hy2_obfs() {
    local had_creds="${1:-0}"
    if [ "$HY2_OBFS" = "1" ] || [ "$HY2_OBFS" = "0" ]; then
        echo "$HY2_OBFS"; return 0
    fi
    local saved
    saved=$(nyx_setting_get "HY2_OBFS_ENABLED")
    if [ "$saved" = "1" ] || [ "$saved" = "0" ]; then
        echo "$saved"; return 0
    fi
    if [ "$had_creds" = "1" ] && [ "${KEEP_CREDS:-1}" = "1" ]; then
        echo "0"; return 0
    fi
    echo "1"
}

# 校验跳跃区间: 起始>=1024, 结束<=65535, 起始<结束, 宽度<=1000
validate_hop_range() {
    local start_p="$1" end_p="$2"
    [[ "$start_p" =~ ^[0-9]+$ ]] && [[ "$end_p" =~ ^[0-9]+$ ]] || return 1
    [ "$start_p" -ge 1024 ] && [ "$end_p" -le 65535 ] && [ "$start_p" -lt "$end_p" ] || return 1
    [ $((end_p - start_p)) -le 1000 ] || return 1
    return 0
}

# 生成每机随机跳跃区间 (宽 80), 避开 $1 中空格分隔的已用端口与正在监听的 UDP 端口
gen_random_hop_range() {
    local avoid=" ${1:-} "
    local width=80 tries=0 start_p end_p p ok
    while [ $tries -lt 100 ]; do
        start_p=$(python3 -c "import random; print(random.randint(20000, 54920))" 2>/dev/null \
            || echo $(( (RANDOM % 34920) + 20000 )))
        end_p=$((start_p + width))
        ok=1
        for p in $avoid; do
            if [ "$p" -ge "$start_p" ] && [ "$p" -le "$end_p" ]; then ok=0; break; fi
        done
        if [ $ok -eq 1 ] && command -v ss >/dev/null 2>&1; then
            if ss -uln 2>/dev/null | awk '{print $5}' | grep -oE ':[0-9]+$' | tr -d : \
               | awk -v a="$start_p" -v b="$end_p" '$1>=a && $1<=b {f=1} END {exit !f}'; then
                ok=0
            fi
        fi
        if [ $ok -eq 1 ]; then
            echo "${start_p}-${end_p}"
            return 0
        fi
        tries=$((tries + 1))
    done
    echo "32000-32080"
}


# --- WARP 路由解锁助手 (v1.0.4) ---
# 默认关; 开启时指定域名经 Cloudflare WARP (WireGuard endpoint) 出站, 其余直连。
# 注册失败一律降级直连并警告, 不影响节点本身。

WARP_DEFAULT_DOMAINS="netflix.com,nflxvideo.net,nflximg.net,nflxext.com,disneyplus.com,dssott.com,hulu.com,hbomax.com,max.com,chat.openai.com,openai.com,oaistatic.com,oaiusercontent.com,anthropic.com,claude.ai,gemini.google.com,generativelanguage.googleapis.com,spotify.com,scdn.co,bbc.co.uk,bbci.co.uk,abema.tv,abema.io,dazn.com,primevideo.com,amazonvideo.com,paramountplus.com,peacocktv.com,crunchyroll.com"

# 解析 WARP 开关: 显式变量 > 已保存设置 > 默认关
resolve_warp_unlock() {
    if [ "$WARP_UNLOCK" = "1" ] || [ "$WARP_UNLOCK" = "0" ]; then
        echo "$WARP_UNLOCK"; return 0
    fi
    local saved
    saved=$(nyx_setting_get "WARP_UNLOCK_ENABLED")
    if [ "$saved" = "1" ] || [ "$saved" = "0" ]; then
        echo "$saved"; return 0
    fi
    echo "0"
}

# 规范化域名后缀清单: 分隔符 , ; 空格; 小写、去 *. 前缀与尾点、去重保序。
# 非法项逐条提示到 stderr 并跳过; 输出逗号分隔清单。$1=原始清单 $2=清单名(提示用)
normalize_domain_list() {
    local raw="${1:-}" label="${2:-域名清单}" item out=""
    raw=$(printf '%s' "$raw" | tr ';' ',' | tr '[:upper:]' '[:lower:]')
    local old_ifs="$IFS"; IFS=', '
    for item in $raw; do
        item="${item#\*.}"; item="${item%.}"
        [ -n "$item" ] || continue
        if [[ "$item" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] \
           && [[ "$item" != *".."* ]] && [ "${#item}" -le 253 ]; then
            case ",${out}," in *",${item},"*) ;; *) out="${out:+${out},}${item}" ;; esac
        else
            echo -e "  ${YELLOW}提示：${label} 中的「${item}」不是合法域名后缀, 已跳过。${NC}" >&2
        fi
    done
    IFS="$old_ifs"
    printf '%s' "$out"
}

domain_list_count() {
    [ -n "${1:-}" ] || { echo 0; return 0; }
    local n=0 item old_ifs="$IFS"; IFS=','
    for item in $1; do [ -n "$item" ] && n=$((n + 1)); done
    IFS="$old_ifs"; echo "$n"
}

domain_list_contains() {
    case ",${1:-}," in *",${2},"*) return 0 ;; *) return 1 ;; esac
}

# 解析自定义分流清单: 显式 none=清空; 显式非空=规范化后采用; 空=沿用已保存设置
# $1=环境变量值 $2=settings 键 $3=清单名
resolve_warp_custom_list() {
    if [ "${1:-}" = "none" ]; then printf ''; return 0; fi
    if [ -n "${1:-}" ]; then normalize_domain_list "$1" "$3"; return 0; fi
    normalize_domain_list "$(nyx_setting_get "$2")" "$3" 2>/dev/null
}

# WARP 分流计数 (基础/追加/直连例外), 供 status/doctor/面板只报数量不报清单。
# 基础清单取部署时保存值 (含整表覆盖), 无保存值时按内置清单计。
warp_domain_counts() {
    local base extra direct item eff_extra=0 old_ifs="$IFS"
    base=$(normalize_domain_list "$(nyx_setting_get WARP_BASE_DOMAINS)" "WARP 基础清单" 2>/dev/null)
    [ -n "$base" ] || base="$WARP_DEFAULT_DOMAINS"
    extra=$(normalize_domain_list "$(nyx_setting_get WARP_EXTRA_DOMAINS)" "WARP 追加清单" 2>/dev/null)
    direct=$(normalize_domain_list "$(nyx_setting_get WARP_DIRECT_DOMAINS)" "WARP 直连例外" 2>/dev/null)
    IFS=','
    for item in $extra; do
        [ -n "$item" ] || continue
        domain_list_contains "$base" "$item" || eff_extra=$((eff_extra + 1))
    done
    IFS="$old_ifs"
    echo "$(domain_list_count "$base") ${eff_extra} $(domain_list_count "$direct")"
}

# WARP 分流计数描述 (基础/追加/直连例外), 供 status/doctor/面板/汇总共用
warp_domain_desc() {
    local wc_base wc_extra wc_direct
    read -r wc_base wc_extra wc_direct <<EOF
$(warp_domain_counts)
EOF
    echo "基础 ${wc_base} / 追加 ${wc_extra} / 直连例外 ${wc_direct}"
}


# --- nyx save-ip 出口救援 (v1.1.0) ---
# 定义: 出口 IP 定位被判中国大陆 (解锁/访问异常) 时, 一键切换 WARP 全局出站
# (sing-box 路由 final 指向 warp-out)。只改出站, 不解决入站被墙; WARP 出口本身
# 也可能被判中国大陆或被部分服务拒绝, 速度可能下降、延迟可能明显上升 (实测可达数倍), 属应急手段, 非保证。
# 原状态 (WARP 分流开关/端点是否存在) 保存于 settings, --off 恢复。

# 解析 save-ip 开关: 显式变量 > 已保存设置 > 默认关
resolve_save_ip() {
    if [ "$SAVE_IP" = "1" ] || [ "$SAVE_IP" = "0" ]; then
        echo "$SAVE_IP"; return 0
    fi
    local saved
    saved=$(nyx_setting_get "SAVE_IP_ENABLED")
    if [ "$saved" = "1" ] || [ "$saved" = "0" ]; then
        echo "$saved"; return 0
    fi
    echo "0"
}

# 解析 Cloudflare trace 输出 (stdin) 为 "loc warp ip"; 缺字段输出空
save_ip_parse_trace() {
    awk -F= '/^loc=/{loc=$2} /^warp=/{warp=$2} /^ip=/{ip=$2}
             END { if (loc != "") printf "%s %s %s", loc, warp, ip }'
}

# WARP endpoint 优选: engage 主机名 anycast 落点由 DNS/BGP 决定, 解析到远端 PoP 时
# 全局出站延迟可达数倍。启用 save-ip 时对官方 ingress 段候选 IP 做 ICMP 测速,
# 明显更快 (>20ms) 才改用候选 IP; 测速失败保持主机名。ICMP 不等同 UDP 隧道质量,
# 只作落点距离的粗筛, 启用后仍有等价验证 + 失败回滚兜底。
warp_ping_avg() {
    ping -c 2 -W 1 -q "$1" 2>/dev/null | awk -F/ '/^(rtt|round-trip)/ {print $5; exit}'
}
warp_pick_endpoint() {
    local host="${1:-engage.cloudflareclient.com}" base best_ip="" best_ms="" ms ip
    base=$(warp_ping_avg "$host")
    for ip in 162.159.193.1 162.159.192.1 162.159.195.1; do
        ms=$(warp_ping_avg "$ip")
        [ -n "$ms" ] || continue
        if [ -z "$best_ms" ] || awk -v a="$ms" -v b="$best_ms" 'BEGIN{exit !(a<b)}'; then
            best_ms="$ms"; best_ip="$ip"
        fi
    done
    [ -n "$best_ip" ] || return 1
    if [ -z "$base" ] || awk -v a="$best_ms" -v b="$base" 'BEGIN{exit !(a+20<b)}'; then
        echo "$best_ip $best_ms ${base:-超时}"; return 0
    fi
    return 1
}

# 诊断当前直连出口定位; 输出 "loc warp ip", 失败返回 1 (调用方降级明示, 不阻断)
save_ip_probe_direct() {
    local out url
    for url in "https://www.cloudflare.com/cdn-cgi/trace" \
               "https://one.one.one.one/cdn-cgi/trace"; do
        out=$(curl -fsS --connect-timeout 5 --max-time 10 "$url" 2>/dev/null) || continue
        out=$(printf '%s' "$out" | save_ip_parse_trace)
        if [ -n "$out" ]; then echo "$out"; return 0; fi
    done
    return 1
}

# 经临时 socks 入站发一次 HTTP 请求; 输出 "http_code size_download",
# curl 传输层失败 (连接/超时/TLS) 返回非 0。不用 -f: 403 等 HTTP 状态码
# 本身证明 TCP+TLS+响应通路已通 (目标拒绝出口 IP/UA 不等于节点不通),
# 状态码不判失败, 只认连接失败。
save_ip_http_via() {
    local port="$1" url="$2" range="${3:-}"
    local args=(-sS --connect-timeout 3 --max-time 10
        --socks5-hostname "127.0.0.1:${port}"
        -o /dev/null -w '%{http_code} %{size_download}')
    [ -n "$range" ] && args+=(-r "$range")
    curl "${args[@]}" "$url"
}

# 多目标任一拿到 HTTP 响应即通过; 全部连接失败才失败 (末次错误写 err_file)
save_ip_http_any() {
    local port="$1" err_file="$2"; shift 2
    local url meta code
    for url in "$@"; do
        if meta=$(save_ip_http_via "$port" "$url" 2>"$err_file"); then
            code="${meta%% *}"
            [ -n "$code" ] && [ "$code" != "000" ] && return 0
        fi
    done
    return 1
}

# 大响应验证: 多目标任一完整下载 >=200KB 通过; 目标以 403 等状态码
# 拒绝但拿到 HTTP 响应也通过 (通路已证, 状态码不判失败); 全部连接
# 失败才失败。Range 目标只取前 256KB, 不整文件下载。
save_ip_probe_download() {
    local port="$1" err_file="$2" saw_response=0 meta code size t url range
    local targets=(
        "https://speed.cloudflare.com/__down?bytes=262144|"
        "https://proof.ovh.net/files/1Mb.dat|0-262143"
        "https://speed.hetzner.de/100MB.bin|0-262143"
    )
    for t in "${targets[@]}"; do
        url="${t%%|*}"; range="${t#*|}"
        if meta=$(save_ip_http_via "$port" "$url" "$range" 2>"$err_file"); then
            code="${meta%% *}"; size="${meta##* }"
            if [ -n "$code" ] && [ "$code" != "000" ]; then
                saw_response=1
                case "$size" in (*[!0-9]*|"") size=0 ;; esac
                [ "$size" -ge 204800 ] && return 0
            fi
        fi
    done
    [ "$saw_response" -eq 1 ]
}

# 经 WARP 验证新出口: 用主 sing-box 实例的临时回环 socks 入站 (tag nyx-saveip-probe,
# 由 save_ip_apply_config on <port> 注入, 验证后 save_ip_remove_probe 移除) 查 trace。
# 不能另起临时 sing-box 实例: 与主服务同用一个 WARP 私钥时, WireGuard 同身份双客户端
# 会互相抢占对端端点, 探针与主流量都可能断。输出 "loc warp ip", 失败原因记
# SAVE_IP_PROBE_ERROR 并返回 1 (调用方自动回滚, 不留未经验证的全局出站)。
save_ip_probe_warp() {
    local port="$1" out err_file tries=0
    SAVE_IP_PROBE_ERROR=""
    err_file=$(mktemp) || { SAVE_IP_PROBE_ERROR="无法创建临时文件"; return 1; }
    out=""
    while [ $tries -lt 5 ]; do
        local trace_url
        for trace_url in "https://www.cloudflare.com/cdn-cgi/trace" \
                         "https://one.one.one.one/cdn-cgi/trace"; do
            if out=$(curl -fsS --connect-timeout 3 --max-time 8 \
                --socks5-hostname "127.0.0.1:${port}" \
                "$trace_url" 2>"$err_file"); then
                break 2
            fi
        done
        out=""; tries=$((tries + 1)); sleep 1
    done
    if [ -z "$out" ]; then
        SAVE_IP_PROBE_ERROR="经临时 socks 入站查询 trace 失败: $(tail -n 1 "$err_file" 2>/dev/null)"
        echo "$SAVE_IP_PROBE_ERROR" >&2
        rm -f "$err_file"; return 1
    fi
    out=$(printf '%s' "$out" | save_ip_parse_trace)
    if [ -z "$out" ]; then
        rm -f "$err_file"
        SAVE_IP_PROBE_ERROR="trace 响应缺少 loc 字段"
        echo "$SAVE_IP_PROBE_ERROR" >&2
        return 1
    fi
    # 客户端等价验证: trace 通不等于节点可用。客户端流量含非 Cloudflare 域名、
    # IP 字面目标、UDP DNS 与较大响应, 任一不通都会表现为节点全挂, 须逐项验。
    # 每项多目标任一通即过, HTTP 状态码 (403 等) 不判失败, 只认连接失败:
    # 单一验证目标拒绝 WARP 出口 IP/UA 不能误判为节点不通触发回滚。
    if ! save_ip_http_any "$port" "$err_file" \
            "https://example.com/" "https://example.net/"; then
        SAVE_IP_PROBE_ERROR="客户端等价验证失败 (domain): 全部目标连接失败: $(tail -n 1 "$err_file" 2>/dev/null)"
        echo "$SAVE_IP_PROBE_ERROR" >&2
        rm -f "$err_file"; return 1
    fi
    if ! save_ip_http_any "$port" "$err_file" \
            "https://1.1.1.1/cdn-cgi/trace" "https://1.0.0.1/cdn-cgi/trace"; then
        SAVE_IP_PROBE_ERROR="客户端等价验证失败 (ip): 全部目标连接失败: $(tail -n 1 "$err_file" 2>/dev/null)"
        echo "$SAVE_IP_PROBE_ERROR" >&2
        rm -f "$err_file"; return 1
    fi
    if ! save_ip_probe_download "$port" "$err_file"; then
        SAVE_IP_PROBE_ERROR="客户端等价验证失败 (download): 全部目标连接失败: $(tail -n 1 "$err_file" 2>/dev/null)"
        echo "$SAVE_IP_PROBE_ERROR" >&2
        rm -f "$err_file"; return 1
    fi
    rm -f "$err_file"
    if ! save_ip_probe_udp_dns "$port"; then
        echo "$SAVE_IP_PROBE_ERROR" >&2
        return 1
    fi
    echo "$out"
}

# 经临时 socks 入站做一次 UDP DNS 查询 (客户端 DNS 常走节点 UDP, TCP 探针覆盖不到)
save_ip_probe_udp_dns() {
    local port="$1"
    SAVE_IP_PROBE_ERROR=""
    python3 - "$port" <<'PYEOF' 2>/dev/null
import socket, struct, sys
port = int(sys.argv[1])
# SOCKS5 UDP ASSOCIATE
s = socket.create_connection(("127.0.0.1", port), timeout=5)
s.sendall(b"\x05\x01\x00")
if s.recv(2) != b"\x05\x00":
    sys.exit(1)
s.sendall(b"\x05\x03\x00\x01\x00\x00\x00\x00\x00\x00")
resp = s.recv(262)
if len(resp) < 10 or resp[1] != 0:
    sys.exit(1)
atyp = resp[3]
if atyp == 1:
    relay = (socket.inet_ntoa(resp[4:8]), struct.unpack(">H", resp[8:10])[0])
elif atyp == 4:
    relay = (socket.inet_ntop(socket.AF_INET6, resp[4:20]), struct.unpack(">H", resp[20:22])[0])
else:
    sys.exit(1)
# DNS 查询 example.com A, 目标 1.1.1.1:53, 失败换 8.8.8.8:53 (单目标不可靠)
qname = b"".join(bytes([len(x)]) + x.encode() for x in "example.com".split(".")) + b"\x00"
dns = struct.pack(">HHHHHH", 0x4e59, 0x0100, 1, 0, 0, 0) + qname + struct.pack(">HH", 1, 1)
for target in ("1.1.1.1", "8.8.8.8"):
    pkt = b"\x00\x00\x00\x01" + socket.inet_aton(target) + struct.pack(">H", 53) + dns
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    u.settimeout(4)
    try:
        u.sendto(pkt, relay)
        data, _ = u.recvfrom(2048)
    except OSError:
        continue
    # SOCKS UDP 头 10 字节 + DNS 头: 校验 ID 与回答数
    if len(data) >= 22 and data[10:12] == b"\x4e\x59":
        ancount = struct.unpack(">H", data[16:18])[0]
        if ancount > 0:
            sys.exit(0)
sys.exit(1)
PYEOF
    if [ $? -ne 0 ]; then
        SAVE_IP_PROBE_ERROR="客户端等价验证失败 (udp-dns): 经节点 UDP DNS 查询无响应"
        return 1
    fi
    return 0
}

# 移除临时探针入站与探针路由规则 (验证后调用, 随后需重启 sing-box)
save_ip_remove_probe() {
    local cfg_file="${WORK_DIR}/singbox.json"
    [ -f "$cfg_file" ] || return 1
    python3 - "$cfg_file" <<'PYEOF'
import json, os, sys
path = sys.argv[1]
cfg = json.load(open(path, encoding="utf-8"))
cfg["inbounds"] = [i for i in cfg.get("inbounds", []) if i.get("tag") != "nyx-saveip-probe"]
route = cfg.get("route", {})
if "rules" in route:
    route["rules"] = [r for r in route["rules"]
                      if "nyx-saveip-probe" not in (r.get("inbound") or [])]
    if not route["rules"]:
        del route["rules"]
tmp = path + ".tmp-saveip"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
os.chmod(tmp, 0o600)
os.replace(tmp, path)
PYEOF
}

# 取一个空闲回环端口供临时探针入站使用
save_ip_free_port() {
    python3 -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); print(s.getsockname()[1]); s.close()" 2>/dev/null
}

# 把 save-ip 状态应用到 singbox.json: $1=on|off, $2=可选临时探针 socks 端口 (仅 on)
# on: 确保 warp-out 端点与分流规则存在 (缺失则注入), route.final=warp-out
# off: route.final=direct; 原状态无 WARP 分流时移除端点与规则, 恢复原配置形态
# 依赖 WARP_* (on 且端点缺失时) 与保存清单; 失败返回 1 且不改原文件 (临时文件校验后替换)
save_ip_apply_config() {
    local mode="$1" probe_port="${2:-}" cfg_file="${WORK_DIR}/singbox.json"
    [ -f "$cfg_file" ] || return 1
    local prev_warp
    prev_warp=$(nyx_setting_get "SAVE_IP_PREV_WARP")
    local err_file rc=0
    err_file=$(mktemp) || return 1
    SAVE_IP_MODE="$mode" SAVE_IP_PREV_WARP_VAL="${prev_warp:-0}" SAVE_IP_PROBE_PORT="$probe_port" \
    SAVE_IP_ENDPOINT_IP="${SAVE_IP_ENDPOINT_IP:-}" SAVE_IP_PREV_ENDPOINT="$(nyx_setting_get SAVE_IP_PREV_ENDPOINT)" \
    WARP_PRIVATE_KEY="${WARP_PRIVATE_KEY:-}" WARP_PEER_PUB="${WARP_PEER_PUB:-}" \
    WARP_ENDPOINT_HOST="${WARP_ENDPOINT_HOST:-}" WARP_ENDPOINT_PORT="${WARP_ENDPOINT_PORT:-}" \
    WARP_ADDR_V4="${WARP_ADDR_V4:-}" WARP_ADDR_V6="${WARP_ADDR_V6:-}" WARP_RESERVED="${WARP_RESERVED:-}" \
    WARP_DOMAINS_SAVED="$(nyx_setting_get WARP_BASE_DOMAINS)" \
    WARP_EXTRA_SAVED="$(nyx_setting_get WARP_EXTRA_DOMAINS)" \
    WARP_DIRECT_SAVED="$(nyx_setting_get WARP_DIRECT_DOMAINS)" \
    python3 - "$cfg_file" 2>"$err_file" <<'PYEOF' || rc=$?
import json, os, sys
path = sys.argv[1]
cfg = json.load(open(path, encoding="utf-8"))
mode = os.environ["SAVE_IP_MODE"]
route = cfg.setdefault("route", {})
endpoints = cfg.get("endpoints", [])
has_warp = any(e.get("tag") == "warp-out" for e in endpoints)

def split_list(raw):
    return [d.strip() for d in (raw or "").split(",") if d.strip()]

if mode == "on":
    if not has_warp:
        if not os.environ.get("WARP_PRIVATE_KEY") or not os.environ.get("WARP_ADDR_V4") \
                or not os.environ.get("WARP_PEER_PUB"):
            print("WARP 账户信息不完整 (私钥/地址/对端公钥缺失), 无法注入 warp-out 端点", file=sys.stderr)
            sys.exit(1)
        addrs = [os.environ["WARP_ADDR_V4"] + "/32"]
        if os.environ.get("WARP_ADDR_V6"):
            addrs.append(os.environ["WARP_ADDR_V6"].split("/")[0] + "/128")
        peer = {
            "address": (os.environ.get("WARP_ENDPOINT_HOST") or "engage.cloudflareclient.com").rsplit(":", 1)[0]
                       if (os.environ.get("WARP_ENDPOINT_HOST") or "").count(":") == 1
                       else (os.environ.get("WARP_ENDPOINT_HOST") or "engage.cloudflareclient.com"),
            "port": int(os.environ.get("WARP_ENDPOINT_PORT") or 2408),
            "public_key": os.environ["WARP_PEER_PUB"],
            "allowed_ips": ["0.0.0.0/0", "::/0"],
            "persistent_keepalive_interval": 25,
        }
        reserved = [int(x) for x in os.environ.get("WARP_RESERVED", "").split(",") if x.strip().isdigit()]
        if reserved:
            peer["reserved"] = reserved
        endpoints.append({"type": "wireguard", "tag": "warp-out", "mtu": 1280,
                          "domain_resolver": {"server": "local", "strategy": "prefer_ipv4"},
                          "address": addrs, "private_key": os.environ["WARP_PRIVATE_KEY"],
                          "peers": [peer]})
        cfg["endpoints"] = endpoints
        rules = []
        direct = split_list(os.environ.get("WARP_DIRECT_SAVED"))
        if direct:
            rules.append({"domain_suffix": direct, "outbound": "direct"})
        domains = split_list(os.environ.get("WARP_DOMAINS_SAVED")) + \
            [d for d in split_list(os.environ.get("WARP_EXTRA_SAVED"))
             if d not in split_list(os.environ.get("WARP_DOMAINS_SAVED"))]
        if domains:
            rules.append({"domain_suffix": domains, "outbound": "warp-out"})
        route["rules"] = rules
    # endpoint 优选 IP (save-ip 启用时测速选出) 与解析策略: 避免主机名解析到
    # IPv6/远端 PoP 拉高全局出站延迟; 原地址由 shell 保存, --off 恢复
    ep_ip = os.environ.get("SAVE_IP_ENDPOINT_IP", "")
    for e in endpoints:
        if e.get("tag") == "warp-out":
            e.setdefault("domain_resolver", {"server": "local", "strategy": "prefer_ipv4"})
            if ep_ip and e.get("peers"):
                e["peers"][0]["address"] = ep_ip
    route["final"] = "warp-out"
    # 客户端目标域名在服务端解析: direct 出站有 prefer_ipv4 策略而 warp-out 没有,
    # AAAA 优先经 WARP v6 出站会全挂 (探针的 Cloudflare 域名恰好走通, 掩盖问题)。
    route["default_domain_resolver"] = {"server": "local", "strategy": "prefer_ipv4"}
    rules = [r for r in route.get("rules", []) if r.get("action") != "hijack-dns"]
    # 客户端 UDP DNS 劫持到本机解析器, 不经 WARP UDP 转发
    route["rules"] = [{"port": 53, "action": "hijack-dns"}] + rules
    probe_port = os.environ.get("SAVE_IP_PROBE_PORT", "")
    if probe_port.isdigit():
        inbounds = [i for i in cfg.get("inbounds", []) if i.get("tag") != "nyx-saveip-probe"]
        inbounds.append({"type": "socks", "tag": "nyx-saveip-probe",
                         "listen": "127.0.0.1", "listen_port": int(probe_port)})
        cfg["inbounds"] = inbounds
        rules = [r for r in route.get("rules", [])
                 if "nyx-saveip-probe" not in (r.get("inbound") or [])]
        # 探针规则排最前: 即使直连例外含 cloudflare.com, 探针也必须走 warp-out
        route["rules"] = [{"inbound": ["nyx-saveip-probe"], "outbound": "warp-out"}] + rules
else:
    route["final"] = "direct"
    route["default_domain_resolver"] = "local"
    if "rules" in route:
        route["rules"] = [r for r in route["rules"] if r.get("action") != "hijack-dns"]
    prev_ep = os.environ.get("SAVE_IP_PREV_ENDPOINT", "")
    if prev_ep:
        for e in endpoints:
            if e.get("tag") == "warp-out" and e.get("peers"):
                e["peers"][0]["address"] = prev_ep
    if os.environ.get("SAVE_IP_PREV_WARP_VAL") != "1":
        cfg["endpoints"] = [e for e in endpoints if e.get("tag") != "warp-out"]
        if not cfg["endpoints"]:
            del cfg["endpoints"]
        route.pop("rules", None)
        route.pop("final", None)
tmp = path + ".tmp-saveip"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
os.chmod(tmp, 0o600)
os.replace(tmp, path)
PYEOF
    if [ $rc -ne 0 ]; then
        SAVE_IP_LAST_ERROR="配置生成失败: $(tail -n 1 "$err_file" 2>/dev/null)"
        [ -n "${SAVE_IP_LAST_ERROR#配置生成失败: }" ] || SAVE_IP_LAST_ERROR="配置生成失败 (python 退出码 ${rc})"
        rm -f "$err_file"
        return 1
    fi
    rm -f "$err_file"
    return 0
}

# 重启 sing-box 并确认 active; 无 systemd 时明示需手动重启, 返回 0
save_ip_restart_singbox() {
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-singbox\\.service"; then
        local out
        if ! out=$(systemctl restart nyx-singbox.service 2>&1); then
            SAVE_IP_LAST_ERROR="sing-box 服务重启失败: $(printf '%s' "$out" | tail -n 1)"
            return 1
        fi
        if ! systemctl is-active --quiet nyx-singbox.service; then
            SAVE_IP_LAST_ERROR="sing-box 重启后未处于 active 状态 (可 journalctl -u nyx-singbox 查看原因)"
            return 1
        fi
    else
        echo -e "  ${YELLOW}提示：未检测到 systemd 服务, 请手动重启 sing-box 使配置生效。${NC}"
    fi
    return 0
}

cmd_save_ip() {
    local arg="${1:-}"
    panel_top "Nyx 出口救援 (save-ip)"
    panel_row "出口 IP 定位异常（被判为中国大陆）时，一键切换 WARP 全局出站。"
    panel_row "${DIM}只改出站, 不解决入站被墙; WARP 出口也可能被判中国大陆或被部分服务拒绝, 速度可能下降、延迟可能明显上升 (实测可达数倍), 属应急手段, 非保证。${NC}"
    if [ ! -f "${WORK_DIR}/singbox.json" ]; then
        echo -e "  ${RED}尚未部署 sing-box 配置, 请先运行 nyx install。${NC}"
        panel_bottom; return 1
    fi
    local enabled
    enabled=$(nyx_setting_get "SAVE_IP_ENABLED")
    if [ "$arg" = "--off" ]; then
        if [ "$enabled" != "1" ]; then
            panel_row "save-ip 当前未启用, 无需恢复。"
            panel_bottom; return 0
        fi
        cp -f "${WORK_DIR}/singbox.json" "${WORK_DIR}/singbox.json.bak-saveip" 2>/dev/null || true
        SAVE_IP_LAST_ERROR=""
        if save_ip_apply_config off && save_ip_restart_singbox; then
            nyx_setting_set "SAVE_IP_ENABLED" "0"
            panel_row "${GREEN}已恢复原出站策略${NC}（$( [ "$(nyx_setting_get SAVE_IP_PREV_WARP)" = "1" ] && echo "WARP 域名分流" || echo "全部直连")）。"
        else
            cp -f "${WORK_DIR}/singbox.json.bak-saveip" "${WORK_DIR}/singbox.json" 2>/dev/null || true
            save_ip_restart_singbox || true
            echo -e "  ${RED}恢复失败 (${SAVE_IP_LAST_ERROR:-未知原因}), 已回滚到操作前配置。${NC}"
            panel_bottom; return 1
        fi
        panel_bottom; return 0
    fi
    if [ -n "$arg" ] && [ "$arg" != "--on" ]; then
        echo -e "  ${RED}用法: nyx save-ip [--off]${NC}"
        panel_bottom; return 2
    fi
    if [ "$enabled" = "1" ]; then
        panel_row "save-ip 已启用 (WARP 全局出站); 恢复原策略: nyx save-ip --off"
        panel_bottom; return 0
    fi
    # 1. 诊断当前直连出口 (失败不阻断)
    local probe loc warp_flag
    if probe=$(save_ip_probe_direct); then
        read -r loc warp_flag _ <<EOF
$probe
EOF
        panel_row "当前直连出口定位: ${loc} (warp=${warp_flag:-off})"
        [ "$loc" = "CN" ] && panel_row "${YELLOW}出口定位为中国大陆, 符合启用条件。${NC}"
    else
        panel_row "${YELLOW}出口定位查询失败, 跳过诊断继续 (不阻断)。${NC}"
    fi
    # 2. 保存原状态并启用 (注册失败回滚, 不改配置)
    nyx_setting_set "SAVE_IP_PREV_WARP" "$(nyx_setting_get WARP_UNLOCK_ENABLED)"
    if ! ensure_warp_account; then
        echo -e "  ${RED}WARP 账户注册失败, 未做任何更改 (节点不受影响, 可稍后重试)。${NC}"
        panel_bottom; return 1
    fi
    # endpoint 优选 (失败保持主机名, 不阻断); 原 peer 地址保存供 --off 恢复
    SAVE_IP_ENDPOINT_IP=""
    local pick pick_ip pick_ms base_ms prev_ep
    prev_ep=$(python3 -c "import json,sys; cfg=json.load(open(sys.argv[1])); print(next((e['peers'][0]['address'] for e in cfg.get('endpoints',[]) if e.get('tag')=='warp-out' and e.get('peers')), ''))" "${WORK_DIR}/singbox.json" 2>/dev/null)
    nyx_setting_set "SAVE_IP_PREV_ENDPOINT" "$prev_ep"
    if pick=$(warp_pick_endpoint "${WARP_ENDPOINT_HOST:-engage.cloudflareclient.com}"); then
        read -r pick_ip pick_ms base_ms <<EOF
$pick
EOF
        SAVE_IP_ENDPOINT_IP="$pick_ip"
        if [ "$base_ms" = "超时" ]; then
            panel_row "WARP endpoint 优选: ${pick_ip} (${pick_ms}ms, 主机名落点超时)"
        else
            panel_row "WARP endpoint 优选: ${pick_ip} (${pick_ms}ms, 主机名落点 ${base_ms}ms)"
        fi
    fi
    cp -f "${WORK_DIR}/singbox.json" "${WORK_DIR}/singbox.json.bak-saveip" 2>/dev/null || true
    SAVE_IP_LAST_ERROR=""
    local probe_port
    probe_port=$(save_ip_free_port)
    if ! save_ip_apply_config on "$probe_port" || ! save_ip_restart_singbox; then
        local fail_reason="${SAVE_IP_LAST_ERROR:-未知原因}"
        cp -f "${WORK_DIR}/singbox.json.bak-saveip" "${WORK_DIR}/singbox.json" 2>/dev/null || true
        save_ip_restart_singbox || true
        echo -e "  ${RED}启用失败 (${fail_reason}), 已回滚到操作前配置。${NC}"
        panel_bottom; return 1
    fi
    nyx_setting_set "SAVE_IP_ENABLED" "1"
    panel_row "${GREEN}已启用 WARP 全局出站${NC} (直连例外清单仍优先直连)。"
    # 3. 经主实例临时探针入站验证新出口 (失败降级明示原因, 不回滚已生效配置)
    local probe_err_file probe_reason=""
    probe_err_file=$(mktemp 2>/dev/null || echo /dev/null)
    if [ -n "$probe_port" ] && probe=$(save_ip_probe_warp "$probe_port" 2>"$probe_err_file"); then
        read -r loc warp_flag _ <<EOF
$probe
EOF
        panel_row "WARP 出口定位: ${loc} (warp=${warp_flag:-off})"
        [ "$loc" = "CN" ] && panel_row "${YELLOW}注意: WARP 出口仍被判中国大陆, 解锁效果可能不达预期; 可 nyx save-ip --off 恢复。${NC}"
    else
        # 验证失败即回滚: 全局出站未经证实可用时不能留坏配置 (全部节点会断)
        probe_reason=$(tail -n 1 "$probe_err_file" 2>/dev/null)
        [ "$probe_err_file" != "/dev/null" ] && rm -f "$probe_err_file"
        cp -f "${WORK_DIR}/singbox.json.bak-saveip" "${WORK_DIR}/singbox.json" 2>/dev/null || true
        save_ip_restart_singbox || true
        nyx_setting_set "SAVE_IP_ENABLED" "0"
        echo -e "  ${RED}WARP 出口验证失败 (${probe_reason:-未取得探针端口}), 已自动回滚到操作前配置, 节点恢复原出站。${NC}"
        panel_row "可稍后重试 nyx save-ip; 若反复失败, 运行 nyx doctor 并查看 journalctl -u nyx-singbox。"
        panel_bottom; return 1
    fi
    [ "$probe_err_file" != "/dev/null" ] && rm -f "$probe_err_file"
    # 4. 移除临时探针入站并重启, 恢复常态配置形态
    if [ -n "$probe_port" ]; then
        if ! save_ip_remove_probe || ! save_ip_restart_singbox; then
            panel_row "${YELLOW}提示: 临时探针入站移除或重启未完成 (${SAVE_IP_LAST_ERROR:-未知原因}); 探针仅监听回环, 可稍后重启 sing-box 或重新部署清理。${NC}"
        fi
    fi
    panel_row "恢复原策略: nyx save-ip --off"
    panel_bottom
    return 0
}

# 解析 WARP 注册响应 JSON (stdin) 为 env 行; 字段不全返回 1
warp_parse_reg() {
    local input
    input=$(cat)
    WARP_REG_JSON="$input" python3 - <<'PYEOF'
import base64, json, os, sys
try:
    d = json.loads(os.environ["WARP_REG_JSON"])
    cfg = d["config"]
    peer = cfg["peers"][0]
    ep = peer["endpoint"]
    host = ep.get("host") or "engage.cloudflareclient.com"
    # 注册响应 host 形如 engage.cloudflareclient.com:2408 (带端口), peer address 须为纯主机名
    host = host.rsplit(":", 1)[0] if host.count(":") == 1 else host
    addrs = cfg["interface"]["addresses"]
    reserved = list(base64.b64decode(cfg.get("client_id", "")))
    if not peer.get("public_key") or not addrs.get("v4"):
        raise ValueError("incomplete")
    print(f"WARP_PEER_PUB={peer['public_key']}")
    print(f"WARP_ENDPOINT_HOST={host}")
    print("WARP_ENDPOINT_PORT=2408")
    print(f"WARP_ADDR_V4={addrs['v4']}")
    print(f"WARP_ADDR_V6={str(addrs.get('v6','')).split('/')[0]}")
    print("WARP_RESERVED=" + ",".join(str(b) for b in reserved))
except Exception:
    sys.exit(1)
PYEOF
}

# 生成 WireGuard 密钥对, 输出 "私钥 公钥" (优先 sing-box, 兜底 openssl X25519)
warp_gen_keypair() {
    if [ -x "${WORK_DIR}/sing-box" ]; then
        local out priv pub
        out=$("${WORK_DIR}/sing-box" generate wg-keypair 2>/dev/null || true)
        priv=$(echo "$out" | awk '/PrivateKey:/ {print $2}')
        pub=$(echo "$out" | awk '/PublicKey:/ {print $2}')
        if [ -n "$priv" ] && [ -n "$pub" ]; then
            echo "$priv $pub"; return 0
        fi
    fi
    python3 - <<'PYEOF'
import base64, os, subprocess, sys, tempfile
# X25519 私钥钳制后经 openssl 导出公钥原始字节
raw = bytearray(os.urandom(32))
raw[0] &= 248; raw[31] &= 127; raw[31] |= 64
# PKCS8 前缀 for X25519
der = bytes.fromhex("302e020100300506032b656e04220420") + bytes(raw)
with tempfile.NamedTemporaryFile(delete=False, suffix=".der") as f:
    f.write(der); path = f.name
try:
    out = subprocess.run(["openssl", "pkey", "-inform", "DER", "-in", path,
                          "-pubout", "-outform", "DER"],
                         capture_output=True, check=True).stdout
    pub = out[-32:]
    print(base64.b64encode(bytes(raw)).decode(), base64.b64encode(pub).decode())
except Exception:
    sys.exit(1)
finally:
    os.unlink(path)
PYEOF
}

# 确保 WARP 账户可用: 已有持久化配置直接复用, 否则注册免费账户。
# 成功输出 0 并导出 WARP_* 变量; 失败返回 1 (调用方降级直连)。
ensure_warp_account() {
    local warp_file="${CONF_DIR}/warp.env"
    if [ "${KEEP_CREDS:-1}" = "1" ] && [ -s "$warp_file" ]; then
        # shellcheck disable=SC1090
        . "$warp_file"
        if [ -n "${WARP_PRIVATE_KEY:-}" ] && [ -n "${WARP_PEER_PUB:-}" ] && [ -n "${WARP_ADDR_V4:-}" ]; then
            return 0
        fi
    fi
    local keys priv pub
    keys=$(warp_gen_keypair) || return 1
    priv=$(echo "$keys" | awk '{print $1}')
    pub=$(echo "$keys" | awk '{print $2}')
    [ -n "$priv" ] && [ -n "$pub" ] || return 1
    local tos resp parsed
    tos=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
    resp=$(curl -fsS --connect-timeout 10 --max-time 25 \
        -X POST "https://api.cloudflareclient.com/v0a2158/reg" \
        -H "CF-Client-Version: a-6.10-2158" \
        -H "User-Agent: okhttp/3.12.1" \
        -H "Content-Type: application/json" \
        -d "{\"key\":\"${pub}\",\"install_id\":\"\",\"fcm_token\":\"\",\"tos\":\"${tos}\",\"model\":\"PC\",\"type\":\"Android\",\"locale\":\"en_US\"}" 2>/dev/null) || return 1
    parsed=$(echo "$resp" | warp_parse_reg) || return 1
    mkdir -p "$CONF_DIR"
    {
        echo "WARP_PRIVATE_KEY=${priv}"
        echo "$parsed"
    } > "${warp_file}.tmp"
    mv -f "${warp_file}.tmp" "$warp_file"
    chmod 600 "$warp_file"
    # shellcheck disable=SC1090
    . "$warp_file"
    return 0
}

gen_random_anytls_padding() {
    python3 - <<'PYEOF'
import json, random
stop_n = random.randint(7, 9)
p0_a = random.randint(20, 45)
p0_b = random.randint(p0_a, p0_a + 35)
p1_a = random.randint(80, 160)
p1_b = random.randint(260, 480)
segs = [f"{random.randint(320,440)}-{random.randint(480,650)}"]
for _ in range(random.randint(3, 5)):
    segs.append("c")
    lo = random.randint(420, 620)
    hi = random.randint(850, 1200)
    segs.append(f"{lo}-{hi}")
p3_a = random.randint(8, 18)
p3_b = random.randint(p3_a, p3_a + 16)
p3_c = random.randint(450, 620)
p3_d = random.randint(850, 1180)

scheme = [
    f"stop={stop_n}",
    f"0={p0_a}-{p0_b}",
    f"1={p1_a}-{p1_b}",
    "2=" + ",".join(segs),
    f"3={p3_a}-{p3_b},{p3_c}-{p3_d}",
]
for idx in range(4, stop_n):
    lo = random.randint(420, 620)
    hi = random.randint(850, 1200)
    scheme.append(f"{idx}={lo}-{hi}")
print(json.dumps(scheme, separators=(",", ":")))
PYEOF
}

get_or_create_sub_token() {
    load_or_gen_cred "SUB_TOKEN" "openssl rand -hex 16"
}

# ------------------------------------------------------------------------------
# ACME 正式证书签发 (支持自动续期，失败优雅回退自签证书)
# ------------------------------------------------------------------------------

# --- IP 证书加密订阅助手 (v1.0.4) ---
# Let's Encrypt shortlived IP 证书 (160 小时, HTTP-01 需 80 可达)。
# 默认关; 任一步失败降级明文 HTTP + 强警告, 不影响节点。

# 解析订阅 HTTPS 开关: 显式变量 > 已保存设置 > 默认关
resolve_sub_https() {
    if [ "$SUB_HTTPS" = "1" ] || [ "$SUB_HTTPS" = "0" ]; then
        echo "$SUB_HTTPS"; return 0
    fi
    local saved
    saved=$(nyx_setting_get "SUB_HTTPS_ENABLED")
    if [ "$saved" = "1" ] || [ "$saved" = "0" ]; then
        echo "$saved"; return 0
    fi
    echo "0"
}

# 确保 acme.sh 已安装 (校验下载, 与域名证书共用); $1=注册邮箱域名后缀
ensure_acme() {
    [ -x /root/.acme.sh/acme.sh ] && return 0
    manifest_set "ACME_INSTALLED_BY_NYX" "1"
    local acme_tar="${WORK_DIR}/acme.tar.gz"
    mkdir -p "$WORK_DIR"
    if download_verified "https://github.com/acmesh-official/acme.sh/archive/refs/tags/${PIN_ACME_VER}.tar.gz" \
            "$acme_tar" "$(pinned_sha256 acme tarball)"; then
        tar -xzf "$acme_tar" -C "$WORK_DIR" >/dev/null 2>&1 || true
        if [ -x "${WORK_DIR}/acme.sh-${PIN_ACME_VER}/acme.sh" ]; then
            (cd "${WORK_DIR}/acme.sh-${PIN_ACME_VER}" && ./acme.sh --install -m "admin@${1:-example.com}" >/dev/null 2>&1) || true
        fi
        rm -rf "${WORK_DIR}/acme.sh-${PIN_ACME_VER}" "$acme_tar"
    fi
    [ -x /root/.acme.sh/acme.sh ]
}

sub_ip_cert_file() { echo "${WORK_DIR}/cert/sub_ip.crt"; }
sub_ip_key_file()  { echo "${WORK_DIR}/cert/sub_ip.key"; }

# 证书文件存在且未过期 (留 12 小时余量) 返回 0
sub_ip_cert_valid() {
    local crt
    crt=$(sub_ip_cert_file)
    [ -s "$crt" ] && [ -s "$(sub_ip_key_file)" ] || return 1
    openssl x509 -in "$crt" -noout -checkend 43200 >/dev/null 2>&1
}

# 当前订阅协议: https 仅当开关开且证书有效, 否则 http
sub_scheme() {
    if [ "$(resolve_sub_https)" = "1" ] && sub_ip_cert_valid; then
        echo "https"
    else
        echo "http"
    fi
}

# 已保存的订阅端口 (ports.env); 未部署/未保存输出空
saved_sub_port() {
    local p=""
    [ -f "${CONF_DIR}/ports.env" ] && p=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
    [[ "$p" =~ ^[0-9]+$ ]] && echo "$p"
}

# 订阅入口展示: 协议 + 端口, 主机用 * 遮蔽, 不含 token
sub_endpoint_label() {
    local p; p=$(saved_sub_port)
    [ -n "$p" ] && echo "$(sub_scheme)://*:${p}"
}

# 临时订阅剩余时间展示; 无 deadline/已过期输出空
sub_remaining_label() {
    local dl="" now left
    [ -f "${WORK_DIR}/nyx-sub.deadline" ] && dl=$(tr -d ' \r\n' < "${WORK_DIR}/nyx-sub.deadline")
    [[ "$dl" =~ ^[0-9]+$ ]] || return 0
    now=$(date +%s); left=$((dl - now))
    [ "$left" -gt 0 ] || return 0
    echo "剩余约 $(( (left + 59) / 60 )) 分钟"
}

# 为公网 IP 申请/续期 shortlived 证书; 成功 0, 失败 1 (调用方降级)
# $1=公网 IPv4
issue_ip_certificate() {
    local ip="$1"
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    if sub_ip_cert_valid; then
        local cert_ip
        cert_ip=$(openssl x509 -in "$(sub_ip_cert_file)" -noout -ext subjectAltName 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
        [ "$cert_ip" = "$ip" ] && return 0
    fi
    # HTTP-01 需要 80 空闲; 被占用直接降级, 不抢占
    if is_port_in_use 80; then
        echo -e "  ${YELLOW}提示：80 端口已被占用, IP 证书申请跳过, 订阅降级明文 HTTP。${NC}"
        return 1
    fi
    ensure_acme "example.com" || return 1
    mkdir -p "${WORK_DIR}/cert"
    manifest_set "IP_CERT_IP" "$ip"
    open_firewall_port 80 "tcp"
    /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
    # shortlived profile: 有效期 160 小时; acme.sh 自带 cron 每日检查续期
    if /root/.acme.sh/acme.sh --issue -d "$ip" --standalone \
            --cert-profile shortlived --keylength ec-256 --force >/dev/null 2>&1; then
        /root/.acme.sh/acme.sh --install-cert -d "$ip" --ecc \
            --key-file "$(sub_ip_key_file)" \
            --fullchain-file "$(sub_ip_cert_file)" \
            --reloadcmd "systemctl restart nyx-sub 2>/dev/null || true" >/dev/null 2>&1 || true
        if sub_ip_cert_valid; then
            chmod 600 "$(sub_ip_key_file)"
            return 0
        fi
    fi
    return 1
}

issue_tls_certificate() {
    local mode="$1"
    local domain="$2"
    local sni_fallback="$3"
    mkdir -p "${WORK_DIR}/cert"

    TLS_IS_OFFICIAL=0
    TLS_SNI="$sni_fallback"

    # 与 Reality 自有域名同域名: 共用 reality_own 证书文件 (acme.sh 按域名只有
    # 一份安装记录, 两套文件会互相顶掉续期目标)。tls.crt/key 以符号链接指向
    # 共用证书, 续期更新目标文件即同步; reload 同时重启 sing-box 与静态站。
    if [ "$mode" = "acme" ] && [ -n "$domain" ] && [ "${REALITY_OWN_ACTIVE:-0}" = "1" ] \
        && [ "$domain" = "$(resolve_reality_own_domain)" ] \
        && reality_own_cert_valid "$domain"; then
        manifest_set "ACME_DOMAIN" "$domain"
        ln -sf "$(reality_own_cert_file)" "${WORK_DIR}/cert/tls.crt"
        ln -sf "$(reality_own_key_file)" "${WORK_DIR}/cert/tls.key"
        refresh_own_domain_cert_install "$domain" "$(reality_own_cert_file)" "$(reality_own_key_file)" \
            "systemctl restart nyx-singbox 2>/dev/null || true; systemctl restart nyx-site 2>/dev/null || true" || true
        TLS_IS_OFFICIAL=1
        TLS_SNI="$domain"
        return 0
    fi
    # 非共用情形先解除旧符号链接, 防后续写 tls.crt/key 时穿透覆盖共用证书
    if [ -L "${WORK_DIR}/cert/tls.crt" ] || [ -L "${WORK_DIR}/cert/tls.key" ]; then
        rm -f "${WORK_DIR}/cert/tls.crt" "${WORK_DIR}/cert/tls.key"
    fi

    if [ "$mode" = "acme" ] && [ -n "$domain" ]; then
        show_progress 54 "正在为域名 ${domain} 申请 Let's Encrypt 正式证书..."
        manifest_set "ACME_DOMAIN" "$domain"
        ensure_acme "$domain" || true
        if [ -x /root/.acme.sh/acme.sh ]; then
            open_firewall_port 80 "tcp"
            /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
            # 纯 IPv6: standalone 校验服务须监听 IPv6, 且域名须有 AAAA 指向本机
            local listen_flag=""
            [ "${ADDR_FAMILY_CODE:-}" = "v6only" ] && listen_flag="--listen-v6"
            # shellcheck disable=SC2086
            if /root/.acme.sh/acme.sh --issue -d "$domain" --standalone $listen_flag --keylength ec-256 --force >/dev/null 2>&1; then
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
            if [ "${ADDR_FAMILY_CODE:-}" = "v6only" ]; then
                echo -e "\n${YELLOW}警告：域名 ${domain} 申请 ACME 证书失败（纯 IPv6 需域名 AAAA 指向本机且 80 端口 IPv6 可达），已自动回退至自签证书。${NC}"
            else
                echo -e "\n${YELLOW}警告：域名 ${domain} 申请 ACME 证书失败（请检查解析与 80 端口），已自动回退至自签证书。${NC}"
            fi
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

# --- Reality 自有域名伪装 (v1.1.0, 可选默认关) ---
# 形态: Reality handshake 目标指向本机静态站 (127.0.0.1 高位端口, 域名正式证书),
# SNI/证书/IP/内容自洽。选型: 复用 python3 标准库 TLS 服务, 不引入 nginx/Caddy;
# sing-box 无静态站入站形态。站点仅监听回环, 不对外开端口, 公网只见 Reality 入站。
# 任一步失败回退借用 SNI, 不阻断部署。静态站为极简中性页面, 无 Nyx 标识。

reality_own_cert_file() { echo "${WORK_DIR}/cert/reality_own.crt"; }
reality_own_key_file()  { echo "${WORK_DIR}/cert/reality_own.key"; }

valid_domain_name() {
    [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]
}

# 解析自有域名: 显式变量 (域名/none) > KEEP_CREDS 沿用已保存 > 关
resolve_reality_own_domain() {
    if [ "$REALITY_DOMAIN" = "none" ] || [ "$REALITY_DOMAIN" = "0" ]; then
        echo ""; return 0
    fi
    if [ -n "$REALITY_DOMAIN" ]; then
        echo "$REALITY_DOMAIN"; return 0
    fi
    if [ "${KEEP_CREDS:-1}" = "1" ]; then
        nyx_setting_get "REALITY_OWN_DOMAIN"
        return 0
    fi
    echo ""
}

# 域名解析结果须含本机公网 IP (v4 或 v6 任一命中); $1=域名 $2=IPv4 $3=IPv6
reality_own_dns_ok() {
    python3 - "$1" "$2" "$3" <<'PYEOF' >/dev/null 2>&1
import socket, sys
domain, ips = sys.argv[1], {x for x in sys.argv[2:4] if x}
try:
    got = {x[4][0] for x in socket.getaddrinfo(domain, 443, proto=socket.IPPROTO_TCP)}
except Exception:
    sys.exit(1)
sys.exit(0 if got & ips else 1)
PYEOF
}

# 证书存在、SAN 含域名且剩余 >30 天返回 0 (KEEP_CREDS 沿用, 免重复签发)
# $1=域名 $2=证书文件 (默认 reality_own.crt) $3=私钥文件 (默认 reality_own.key)
reality_own_cert_valid() {
    local crt="${2:-$(reality_own_cert_file)}" key="${3:-$(reality_own_key_file)}"
    [ -s "$crt" ] && [ -s "$key" ] || return 1
    openssl x509 -in "$crt" -noout -checkend 2592000 >/dev/null 2>&1 || return 1
    openssl x509 -in "$crt" -noout -ext subjectAltName 2>/dev/null | grep -q "DNS:$1"
}

# 为自有域名签发正式证书并安装到指定文件: $1=域名 $2=证书 $3=私钥 $4=reloadcmd
# 返回 0 成功; 2=80 被占用 3=acme.sh 安装失败 4=签发失败 5=签发后校验未通过
issue_own_domain_cert() {
    local domain="$1" crt="$2" key="$3" reloadcmd="$4"
    # HTTP-01 需要 80 空闲; 各证书先后串行签发不冲突, 被占直接返回不抢占
    is_port_in_use 80 && return 2
    ensure_acme "$domain" || return 3
    open_firewall_port 80 "tcp"
    /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
    local listen_flag=""
    [ "${ADDR_FAMILY_CODE:-}" = "v6only" ] && listen_flag="--listen-v6"
    # shellcheck disable=SC2086
    /root/.acme.sh/acme.sh --issue -d "$domain" --standalone $listen_flag \
        --keylength ec-256 --force >/dev/null 2>&1 || return 4
    /root/.acme.sh/acme.sh --install-cert -d "$domain" --ecc \
        --key-file "$key" --fullchain-file "$crt" \
        --reloadcmd "$reloadcmd" >/dev/null 2>&1 || true
    reality_own_cert_valid "$domain" "$crt" "$key" || return 5
    chmod 600 "$key"
    return 0
}

# 证书已有效时重跑 --install-cert, 确认续期目标文件与 reloadcmd 为当前形态
# (存量机新增共用方时必须更新 reloadcmd, 否则续期只重启旧服务)
refresh_own_domain_cert_install() {
    [ -x /root/.acme.sh/acme.sh ] || return 1
    /root/.acme.sh/acme.sh --install-cert -d "$1" --ecc \
        --key-file "$3" --fullchain-file "$2" \
        --reloadcmd "$4" >/dev/null 2>&1
}

write_reality_own_site() {
    mkdir -p "${WORK_DIR}/site"
    cat > "${WORK_DIR}/site/index.html" <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>Welcome</title></head>
<body><h1>Welcome</h1><p>This site is under construction.</p></body>
</html>
EOF
    cat > "${WORK_DIR}/site_server.py" <<'EOF'
import argparse
import http.server
import os
import ssl

def make_handler(root):
    class SiteHandler(http.server.BaseHTTPRequestHandler):
        server_version = "WebServer"
        sys_version = ""

        def log_message(self, format, *args):
            pass

        def _reply(self, head_only):
            path = self.path.split("?", 1)[0]
            if path not in ("/", "/index.html"):
                body = b"404 Not Found\n"
                self.send_response(404)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                if not head_only:
                    self.wfile.write(body)
                return
            with open(os.path.join(root, "index.html"), "rb") as f:
                body = f.read()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if not head_only:
                self.wfile.write(body)

        def do_GET(self):
            self._reply(False)

        def do_HEAD(self):
            self._reply(True)

    return SiteHandler

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--root", required=True)
    parser.add_argument("--cert", required=True)
    parser.add_argument("--key", required=True)
    args = parser.parse_args()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.set_alpn_protocols(["http/1.1"])
    ctx.load_cert_chain(args.cert, args.key)

    # TLS 握手在每条连接自己的线程里做并设超时: 若包监听 socket, 握手发生在
    # accept 主循环, 一条不完成握手的连接 (探测/扫描/Reality 镜像) 会堵死
    # 后续全部 dest 连接, 表现为 doctor 探针超时与 Reality 认证失败。
    class SiteServer(http.server.ThreadingHTTPServer):
        daemon_threads = True

        def process_request_thread(self, request, client_address):
            try:
                request.settimeout(5)
                tls = ctx.wrap_socket(request, server_side=True)
                tls.settimeout(10)
            except Exception:
                try:
                    request.close()
                except Exception:
                    pass
                return
            try:
                self.finish_request(tls, client_address)
            except Exception:
                self.handle_error(tls, client_address)
            finally:
                self.shutdown_request(tls)

    server = SiteServer(("127.0.0.1", args.port), make_handler(args.root))
    server.serve_forever()

if __name__ == "__main__":
    main()
EOF
}

stop_reality_own_site() {
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-site\.service"; then
        systemctl stop nyx-site.service >/dev/null 2>&1 || true
        systemctl disable nyx-site.service >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/nyx-site.service
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    if [ -f "${WORK_DIR}/nyx-site.pid" ]; then
        local pid
        pid=$(tr -d ' \r\n' < "${WORK_DIR}/nyx-site.pid")
        if [[ "$pid" =~ ^[0-9]+$ ]] && [ "$pid" != "$$" ]; then
            kill "$pid" >/dev/null 2>&1 || true
        fi
        rm -f "${WORK_DIR}/nyx-site.pid"
    fi
}

# 本机站健康检查: 经回环以域名 SNI 做 TLS 握手并取页面, 部署与 doctor 共用。
# 用 python3 直连而非 curl: 与静态站同运行时, 不受 curl 配置/代理环境影响;
# 回环探针不验证书链 (证书有效性由 doctor 证书项单独检查), 但须完成握手拿到响应。
# $1=域名 $2=端口 $3=尝试次数 (默认 5)
reality_own_site_ok() {
    local domain="$1" port="$2" tries="${3:-5}" i
    for i in $(seq 1 "$tries"); do
        if python3 - "$domain" "$port" <<'PYEOF' >/dev/null 2>&1
import socket, ssl, sys
domain, port = sys.argv[1], int(sys.argv[2])
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
ctx.set_alpn_protocols(["http/1.1"])
try:
    with socket.create_connection(("127.0.0.1", port), timeout=2) as raw:
        with ctx.wrap_socket(raw, server_hostname=domain) as tls:
            tls.sendall(f"GET / HTTP/1.1\r\nHost: {domain}\r\nConnection: close\r\n\r\n".encode())
            data = b""
            while len(data) < 65536:
                chunk = tls.recv(4096)
                if not chunk:
                    break
                data += chunk
except Exception:
    sys.exit(1)
sys.exit(0 if b" 200 " in data.split(b"\r\n", 1)[0] and b"Welcome" in data else 1)
PYEOF
        then
            return 0
        fi
        [ "$i" -lt "$tries" ] && sleep 0.6
    done
    return 1
}

# 回退借用 SNI: $1=原因 $2=域名; 不阻断部署
reality_own_fallback() {
    echo -e "  ${YELLOW}提示：Reality 自有域名伪装未生效 ($1), 已回退借用 SNI 模式, 节点照常部署。${NC}"
    stop_reality_own_site
    REALITY_OWN_ACTIVE=0
    REALITY_OWN_FALLBACK_REASON="$1"
    if [ "$REALITY_SNI" = "$2" ] || [ -z "$REALITY_SNI" ]; then
        REALITY_SNI="${REALITY_FALLBACK_SNI:-www.microsoft.com}"
    fi
    REALITY_DEST_HOST="$REALITY_SNI"
    REALITY_DEST_PORT=443
    nyx_setting_set "REALITY_OWN_ENABLED" "0"
    [ -n "$2" ] && nyx_setting_set "REALITY_OWN_DOMAIN" "$2"
    audit_log "reality-own-domain fallback: $1"
}

# 启用自有域名伪装: DNS 检查 -> 证书 (复用 acme.sh HTTP-01) -> 本机站 -> 健康检查
# $1=公网 IPv4 $2=公网 IPv6; 成功 0, 关/回退 1 (调用方不中止)
setup_reality_own_domain() {
    local server_ip="$1" server_ipv6="$2" domain
    REALITY_OWN_ACTIVE=0
    REALITY_OWN_FALLBACK_REASON=""
    REALITY_DEST_HOST="$REALITY_SNI"
    REALITY_DEST_PORT=443
    domain=$(resolve_reality_own_domain)
    if [ -z "$domain" ]; then
        nyx_setting_set "REALITY_OWN_ENABLED" "0"
        if [ "$REALITY_DOMAIN" = "none" ] || [ "$REALITY_DOMAIN" = "0" ]; then
            nyx_setting_set "REALITY_OWN_DOMAIN" ""
            manifest_set "REALITY_OWN_DOMAIN" ""
        fi
        return 1
    fi
    if [ $((P_REALITY_VISION + P_REALITY_GRPC)) -eq 0 ]; then
        reality_own_fallback "未选择 Reality 协议" "$domain"; return 1
    fi
    if [ "$VPS_MODE" = "2" ]; then
        reality_own_fallback "NAT 模式直连不可达" "$domain"; return 1
    fi
    if ! valid_domain_name "$domain"; then
        reality_own_fallback "域名格式无效: ${domain}" "$domain"; return 1
    fi
    show_progress 52 "正在配置 Reality 自有域名伪装 (${domain})..."
    if ! reality_own_dns_ok "$domain" "$server_ip" "$server_ipv6"; then
        reality_own_fallback "域名解析未指向本机公网 IP, 请检查 A/AAAA 记录 (仅 DNS, 不要开 CDN 代理)" "$domain"
        return 1
    fi
    mkdir -p "${WORK_DIR}/cert"
    manifest_set "REALITY_OWN_DOMAIN" "$domain"
    if ! reality_own_cert_valid "$domain"; then
        local cert_rc=0
        issue_own_domain_cert "$domain" "$(reality_own_cert_file)" "$(reality_own_key_file)" \
            "systemctl restart nyx-site 2>/dev/null || true" || cert_rc=$?
        case "$cert_rc" in
            0) ;;
            2) reality_own_fallback "80 端口被占用, 证书无法签发" "$domain"; return 1 ;;
            3) reality_own_fallback "acme.sh 安装失败" "$domain"; return 1 ;;
            5) reality_own_fallback "证书签发后校验未通过" "$domain"; return 1 ;;
            *) reality_own_fallback "证书签发失败, 请检查解析与 80 端口可达性" "$domain"; return 1 ;;
        esac
    fi
    REALITY_OWN_SITE_PORT=$(alloc_port "REALITY_OWN_SITE" 18000 19000)
    write_reality_own_site
    create_systemd_service "nyx-site" "Web Server" \
        "/usr/bin/python3 ${WORK_DIR}/site_server.py --port ${REALITY_OWN_SITE_PORT} --root ${WORK_DIR}/site --cert $(reality_own_cert_file) --key $(reality_own_key_file)"
    if ! reality_own_site_ok "$domain" "$REALITY_OWN_SITE_PORT"; then
        reality_own_fallback "本机静态站健康检查未通过" "$domain"; return 1
    fi
    REALITY_SNI="$domain"
    REALITY_DEST_HOST="127.0.0.1"
    REALITY_DEST_PORT="$REALITY_OWN_SITE_PORT"
    REALITY_OWN_ACTIVE=1
    nyx_setting_set "REALITY_OWN_ENABLED" "1"
    nyx_setting_set "REALITY_OWN_DOMAIN" "$domain"
    audit_log "reality-own-domain enabled"
    echo -e "  ${GREEN}Reality 自有域名伪装已生效: SNI=${domain}, handshake 目标=本机静态站 (127.0.0.1:${REALITY_OWN_SITE_PORT})。${NC}"
    echo -e "  ${DIM}提示：浏览器直访 https://${domain} 需 Reality 占用 443 (PREFER_443=1); 非 443 时伪装仍成立, 直访不通属预期。${NC}"
    return 0
}

# doctor 证书到期检查: $1=证书文件 $2=名称 $3=过期下一步 $4=缺失说明
doctor_cert_report() {
    local crt="$1" label="$2"
    if [ -s "$crt" ] && command -v openssl >/dev/null 2>&1; then
        if openssl x509 -in "$crt" -noout -checkend 0 >/dev/null 2>&1; then
            local exp
            exp=$(openssl x509 -in "$crt" -noout -enddate 2>/dev/null | cut -d= -f2-)
            if openssl x509 -in "$crt" -noout -checkend 604800 >/dev/null 2>&1; then
                doctor_report pass "${label}证书有效 (到期 ${exp})"
            else
                doctor_report warn "${label}证书 7 天内到期 (${exp}); 下一步: 确认 acme.sh 续期 cron, 或重新部署"
            fi
        else
            doctor_report fail "${label}证书已过期; 下一步: $3"
        fi
    else
        doctor_report fail "$4; 下一步: 重新部署签发"
    fi
}

# doctor 只读检查: 自有域名伪装 (未启用只报信息行)
doctor_reality_own() {
    if [ "$(nyx_setting_get REALITY_OWN_ENABLED)" != "1" ]; then
        doctor_report info "Reality 自有域名伪装未启用 (借用 SNI 模式)"
        return 0
    fi
    local domain masked probe p_status p_count p_ms
    domain=$(nyx_setting_get REALITY_OWN_DOMAIN)
    masked="***.${domain#*.}"
    [ "$masked" = "***.${domain}" ] && masked="***"
    doctor_report pass "Reality 自有域名伪装已启用 (域名 ${masked}, 已遮蔽首段)"
    if [ -n "$domain" ]; then
        probe=$(doctor_dns_probe "$domain" A)
        read -r p_status p_count p_ms <<EOF
$probe
EOF
        if [ "$p_status" = "ok" ]; then
            doctor_report pass "自有域名 DNS A 解析正常 (${p_count} 个结果, ${p_ms}ms)"
        else
            doctor_report warn "自有域名 DNS A 解析失败; 下一步: 检查 A 记录是否指向本机且未开 CDN 代理"
        fi
    fi
    doctor_cert_report "$(reality_own_cert_file)" "自有域名" \
        "重新部署续期, 期间建议回退借用 SNI" "自有域名伪装已启用但证书缺失"
    local site_port=""
    [ -f "${CONF_DIR}/ports.env" ] && site_port=$(grep "^REALITY_OWN_SITE=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2 | tr -d ' \r\n')
    if [ -n "$domain" ] && [[ "$site_port" =~ ^[0-9]+$ ]]; then
        if reality_own_site_ok "$domain" "$site_port" 3; then
            doctor_report pass "本机静态站响应正常 (127.0.0.1:${site_port})"
        else
            doctor_report fail "本机静态站无响应 (127.0.0.1:${site_port}); 下一步: systemctl status nyx-site 查看原因"
        fi
    else
        doctor_report warn "未找到本机静态站端口记录; 下一步: 重新部署"
    fi
    # dest 连通性: 配置 handshake 目标应为回环静态站
    local dest=""
    if [ -f "${WORK_DIR}/singbox.json" ]; then
        dest=$(python3 - "${WORK_DIR}/singbox.json" <<'PYEOF' 2>/dev/null
import json, sys
cfg = json.load(open(sys.argv[1]))
for ib in cfg.get("inbounds", []):
    hs = ib.get("tls", {}).get("reality", {}).get("handshake", {})
    if hs:
        print(f"{hs.get('server','')}:{hs.get('server_port','')}")
        break
PYEOF
)
    fi
    case "$dest" in
        "127.0.0.1:${site_port}")
            doctor_report pass "Reality handshake 目标指向本机静态站 (${dest})" ;;
        "")
            doctor_report warn "未在配置中找到 Reality handshake 目标; 下一步: 重新部署" ;;
        *)
            doctor_report warn "Reality handshake 目标为 ${dest}, 非本机静态站; 可能已回退借用 SNI, 下一步: 重新部署并查看回退原因" ;;
    esac
}

# --- NaiveProxy (可选默认关, 必须有自有域名) ---
# 形态: sing-box naive 入站 TCP-only (HTTP/2 over TLS), 随机高位端口与
# Reality 443 共存, 不进 PREFER_443 链。正式证书是硬前提 (客户端无法跳过
# 证书校验, 自签节点必死), 无域名/DNS/证书任一步失败只跳过本协议并明示,
# 其余协议照常部署; Naive 为唯一协议时部署入口提前硬报错 (见
# validate_naive_only_early)。UDP 经 UoT 转发, 不承诺游戏级 UDP。

naive_cert_file() { echo "${WORK_DIR}/cert/naive.crt"; }
naive_key_file()  { echo "${WORK_DIR}/cert/naive.key"; }

# 解析 Naive 域名: 显式 NAIVE_DOMAIN (none=明确不用) > 已保存 NAIVE_DOMAIN
# > 显式 REALITY_DOMAIN > 已保存 Reality 域名 > 空。已保存 Naive 排在显式
# Reality 之前, 防改 Reality 域名顺带改掉 Naive。
resolve_naive_domain() {
    if [ "$NAIVE_DOMAIN" = "none" ] || [ "$NAIVE_DOMAIN" = "0" ]; then
        echo ""; return 0
    fi
    if [ -n "$NAIVE_DOMAIN" ]; then
        echo "$NAIVE_DOMAIN"; return 0
    fi
    if [ "${KEEP_CREDS:-1}" = "1" ]; then
        local saved
        saved=$(nyx_setting_get "NAIVE_DOMAIN")
        if [ -n "$saved" ]; then
            echo "$saved"; return 0
        fi
    fi
    if [ -n "$REALITY_DOMAIN" ] && [ "$REALITY_DOMAIN" != "none" ] && [ "$REALITY_DOMAIN" != "0" ]; then
        echo "$REALITY_DOMAIN"; return 0
    fi
    if [ "${KEEP_CREDS:-1}" = "1" ]; then
        nyx_setting_get "REALITY_OWN_DOMAIN"
        return 0
    fi
    echo ""
}

# 域名当前解析结果 (逗号分隔, 无结果输出空), 供 DNS 不符时报实际结果
naive_dns_actual() {
    python3 - "$1" <<'PYEOF' 2>/dev/null
import socket, sys
try:
    got = sorted({x[4][0] for x in socket.getaddrinfo(sys.argv[1], 443, proto=socket.IPPROTO_TCP)})
except Exception:
    got = []
print(",".join(got))
PYEOF
}

# 跳过 Naive: $1=原因 (含下一步) $2=域名; 不阻断部署
naive_skip() {
    echo -e "  ${YELLOW}提示：NaiveProxy 未生效 ($1), 已跳过该协议, 其余协议照常部署。${NC}"
    NAIVE_ACTIVE=0
    NAIVE_SKIP_REASON="$1"
    nyx_setting_set "NAIVE_ENABLED" "0"
    [ -n "$2" ] && nyx_setting_set "NAIVE_DOMAIN" "$2"
    audit_log "naive skipped: $1"
    return 1
}

# 启用 Naive: 域名解析 -> 证书三情形 -> 生效标志; 成功 0, 关/跳过 1
# 证书三情形 (acme.sh 按域名只有一份安装记录, 同域名不得两套文件):
#   与 Reality 域名相同 -> 共用 reality_own.crt, 续期双重启 sing-box+静态站
#   与 ACME 域名相同   -> 正式证书时指向 tls.crt; 自签回退时跳过, 绝不另签
#   独立域名           -> 自有 naive.crt, 续期重启 sing-box
# $1=公网 IPv4 $2=公网 IPv6; 须在 setup_reality_own_domain 与
# issue_tls_certificate 之后调用 (才能判断共用关系与 TLS_IS_OFFICIAL)
setup_naive_domain() {
    local server_ip="$1" server_ipv6="$2" domain
    NAIVE_ACTIVE=0
    NAIVE_RESOLVED_DOMAIN=""
    NAIVE_CERT_PATH=""
    NAIVE_KEY_PATH=""
    NAIVE_SKIP_REASON=""
    if [ "${P_NAIVE:-0}" != "1" ]; then
        # 未选重装: 仅此前启用过才写关闭键; 从未启用机器 settings 零新增,
        # 域名/端口/凭证/证书保留, 下次启用沿用
        [ "$(nyx_setting_get NAIVE_ENABLED)" = "1" ] && nyx_setting_set "NAIVE_ENABLED" "0"
        return 1
    fi
    domain=$(resolve_naive_domain)
    if [ -z "$domain" ]; then
        if [ "$NAIVE_DOMAIN" = "none" ] || [ "$NAIVE_DOMAIN" = "0" ]; then
            nyx_setting_set "NAIVE_DOMAIN" ""
            manifest_set "NAIVE_DOMAIN" ""
            naive_skip "NAIVE_DOMAIN=none 明确不用自有域名; 下一步: 设置 NAIVE_DOMAIN=你的域名 (已解析到本机) 后重新部署" ""
        else
            naive_skip "未提供自有域名, NaiveProxy 必须有域名与正式证书; 下一步: 设置 NAIVE_DOMAIN=你的域名 (已解析到本机) 后重新部署" ""
        fi
        return 1
    fi
    if ! valid_domain_name "$domain"; then
        naive_skip "域名格式无效: ${domain}; 下一步: 检查 NAIVE_DOMAIN 后重新部署" "$domain"
        return 1
    fi
    local reality_domain
    reality_domain=$(resolve_reality_own_domain)
    # 与 Reality 同域名且同因失败 (DNS/证书/NAT): 合并明示, 不重复签发
    if [ "$domain" = "$reality_domain" ] && [ "${REALITY_OWN_ACTIVE:-0}" != "1" ] \
        && [ -n "${REALITY_OWN_FALLBACK_REASON:-}" ] \
        && [ "$REALITY_OWN_FALLBACK_REASON" != "未选择 Reality 协议" ] \
        && ! reality_own_cert_valid "$domain"; then
        naive_skip "与 Reality 自有域名同因未生效 (${REALITY_OWN_FALLBACK_REASON}); 下一步: 处理上述原因后重新部署" "$domain"
        return 1
    fi
    if [ "$VPS_MODE" = "2" ]; then
        naive_skip "NAT 模式直连不可达; 下一步: 在独立公网 IP VPS 上部署, 或改用 Argo 隧道协议" "$domain"
        return 1
    fi
    show_progress 56 "正在配置 NaiveProxy (${domain})..."
    if ! reality_own_dns_ok "$domain" "$server_ip" "$server_ipv6"; then
        local actual
        actual=$(naive_dns_actual "$domain")
        naive_skip "域名解析未指向本机公网 IP (当前解析: ${actual:-无结果}); 下一步: 检查 A/AAAA 记录 (仅 DNS, 不要开 CDN 代理), 改好后重新部署补装" "$domain"
        return 1
    fi
    mkdir -p "${WORK_DIR}/cert"
    manifest_set "NAIVE_DOMAIN" "$domain"
    local crt="" key="" reloadcmd=""
    if [ "$domain" = "$reality_domain" ]; then
        crt=$(reality_own_cert_file); key=$(reality_own_key_file)
        reloadcmd="systemctl restart nyx-singbox 2>/dev/null || true; systemctl restart nyx-site 2>/dev/null || true"
    elif [ -n "${ACME_DOMAIN:-}" ] && [ "$domain" = "$ACME_DOMAIN" ]; then
        if [ "${TLS_IS_OFFICIAL:-0}" != "1" ]; then
            naive_skip "域名与 ACME 域名相同但当前为自签证书, NaiveProxy 需正式证书; 下一步: CERT_MODE=acme 重新部署, 或为 NaiveProxy 设置独立 NAIVE_DOMAIN" "$domain"
            return 1
        fi
        crt="${WORK_DIR}/cert/tls.crt"; key="${WORK_DIR}/cert/tls.key"
    else
        crt=$(naive_cert_file); key=$(naive_key_file)
        reloadcmd="systemctl restart nyx-singbox 2>/dev/null || true"
    fi
    if [ -n "$reloadcmd" ]; then
        if reality_own_cert_valid "$domain" "$crt" "$key"; then
            # 存量证书沿用时也要确认续期目标与 reloadcmd 为当前共用形态
            if ! refresh_own_domain_cert_install "$domain" "$crt" "$key" "$reloadcmd"; then
                echo -e "  ${YELLOW}提示：NaiveProxy 证书续期记录未能确认 (acme.sh 安装记录缺失), 证书到期前请重新部署; 下一步: 确认 /root/.acme.sh 下该域名记录存在。${NC}"
            fi
        else
            local cert_rc=0
            issue_own_domain_cert "$domain" "$crt" "$key" "$reloadcmd" || cert_rc=$?
            case "$cert_rc" in
                0) ;;
                2) naive_skip "80 端口被占用, 证书无法签发; 下一步: 释放 80 端口后重新部署" "$domain"; return 1 ;;
                3) naive_skip "acme.sh 安装失败; 下一步: 检查网络后重新部署" "$domain"; return 1 ;;
                5) naive_skip "证书签发后校验未通过; 下一步: 检查解析与 80 端口可达性后重新部署" "$domain"; return 1 ;;
                *) naive_skip "证书签发失败 (解析/80 端口/限流均可能); 下一步: 检查解析与 80 端口可达性后重新部署" "$domain"; return 1 ;;
            esac
        fi
    fi
    NAIVE_ACTIVE=1
    NAIVE_RESOLVED_DOMAIN="$domain"
    NAIVE_CERT_PATH="$crt"
    NAIVE_KEY_PATH="$key"
    nyx_setting_set "NAIVE_ENABLED" "1"
    nyx_setting_set "NAIVE_DOMAIN" "$domain"
    nyx_setting_set "NAIVE_CERT_PATH" "$crt"
    audit_log "naive enabled"
    echo -e "  ${GREEN}NaiveProxy 已生效: ${domain} (TCP HTTP/2 over TLS, 随机高位端口与 Reality 共存)。${NC}"
    echo -e "  ${DIM}启用代价: 必须有自有域名与正式证书, 走随机高位端口 (非 443, 伪装弱一截仍为真 TLS+h2), UDP 经 UoT 转发。${NC}"
    echo -e "  ${DIM}客户端支持: Shadowrocket >=2.2.79 支持; Mihomo 内核 >=v1.19.36 支持 (独立订阅 clash-naive.yaml); Clash Verge Rev 当前捆绑内核不支持, 导入含 Naive 的订阅会整份校验失败; FlClash 官方版未提 Naive 支持; Surge 不支持。主订阅 clash.yaml 不含 Naive, 现有客户端订阅不受影响。${NC}"
    return 0
}

# doctor 只读检查: NaiveProxy (未启用静默, 存量机 doctor 输出不变)
doctor_naive() {
    [ "$(nyx_setting_get NAIVE_ENABLED)" = "1" ] || return 0
    local domain masked crt
    domain=$(nyx_setting_get NAIVE_DOMAIN)
    masked="***.${domain#*.}"
    [ "$masked" = "***.${domain}" ] && masked="***"
    doctor_report pass "NaiveProxy 已启用 (域名 ${masked}, 已遮蔽首段)"
    if [ -n "$domain" ]; then
        local probe p_status p_count p_ms
        probe=$(doctor_dns_probe "$domain" A)
        read -r p_status p_count p_ms <<EOF
$probe
EOF
        if [ "$p_status" = "ok" ]; then
            doctor_report pass "NaiveProxy 域名 DNS A 解析正常 (${p_count} 个结果, ${p_ms}ms)"
        else
            doctor_report warn "NaiveProxy 域名 DNS A 解析失败; 下一步: 检查 A 记录是否指向本机且未开 CDN 代理"
        fi
    fi
    crt=$(nyx_setting_get NAIVE_CERT_PATH)
    [ -n "$crt" ] || crt=$(naive_cert_file)
    doctor_cert_report "$crt" "NaiveProxy" \
        "重新部署续期" "NaiveProxy 已启用但证书缺失 (${crt})"
    local has_inbound=0
    if [ -f "${WORK_DIR}/singbox.json" ]; then
        grep -q '"tag": "naive-in"' "${WORK_DIR}/singbox.json" 2>/dev/null && has_inbound=1
    fi
    if [ $has_inbound -eq 1 ]; then
        doctor_report pass "NaiveProxy 入站已写入 sing-box 配置"
    else
        doctor_report warn "NaiveProxy 已启用但配置中无 naive 入站; 下一步: 重新部署生成配置"
    fi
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
    local units=("nyx-singbox" "nyx-argo-router" "nyx-cloudflared" "nyx-snell" "nyx-sudoku" "nyx-sub" "nyx-hy2-hop" "nyx-site")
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
# 安全订阅服务 (禁止目录遍历 + 精确Token路径白名单 + 双 YAML + 限时自动关闭)
# ------------------------------------------------------------------------------
write_sub_server_script() {
    cat > "${WORK_DIR}/sub_server.py" <<'EOF'
import argparse
import http.server
import os
import socket
import ssl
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
        f"/{token}/clash-legacy.yaml": ("clash-legacy.yaml", "text/yaml; charset=utf-8"),
        f"/{token}/clash-naive.yaml": ("clash-naive.yaml", "text/yaml; charset=utf-8"),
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
    parser.add_argument("--cert", default="")
    parser.add_argument("--key", default="")
    args = parser.parse_args()

    handler = make_handler(args.root, args.token)
    try:
        server = DualStackServer(("::", args.port), handler)
    except Exception:
        http.server.ThreadingHTTPServer.allow_reuse_address = True
        server = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), handler)

    if args.cert and args.key and os.path.isfile(args.cert) and os.path.isfile(args.key):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(args.cert, args.key)
        server.socket = ctx.wrap_socket(server.socket, server_side=True)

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

    local tls_args=""
    if [ "$(sub_scheme)" = "https" ]; then
        tls_args="--cert $(sub_ip_cert_file) --key $(sub_ip_key_file)"
    fi

    if has_systemd && [ "$timeout_sec" -eq 0 ]; then
        create_systemd_service "nyx-sub" "Nyx Subscription Server" \
            "/usr/bin/python3 ${WORK_DIR}/sub_server.py --port ${sub_port} --root ${WEB_ROOT} --token ${sub_token} --timeout 0 ${tls_args}"
    else
        # shellcheck disable=SC2086
        nohup python3 "${WORK_DIR}/sub_server.py" --port "${sub_port}" --root "${WEB_ROOT}" --token "${sub_token}" --timeout "${timeout_sec}" $tls_args >/dev/null 2>&1 &
        echo $! > "${WORK_DIR}/nyx-sub.pid"
        if [ "$timeout_sec" -gt 0 ]; then
            # 超时后自动撤回防火墙放行 (旧版仅关进程、规则残留)
            local deadline=$(( $(date +%s) + timeout_sec ))
            echo "$deadline" > "${WORK_DIR}/nyx-sub.deadline"
            nohup bash -c "sleep ${timeout_sec}; [ \"\$(cat '${WORK_DIR}/nyx-sub.deadline' 2>/dev/null)\" = '${deadline}' ] && '${BIN_LINK}' sub-off" >/dev/null 2>&1 &
            echo $! > "${WORK_DIR}/nyx-sub-revoke.pid"
        fi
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
    if [ -f "${WORK_DIR}/nyx-sub-revoke.pid" ]; then
        local rpid
        rpid=$(tr -d ' \r\n' < "${WORK_DIR}/nyx-sub-revoke.pid")
        # 仅当不是超时自动撤回进程自身调用时才杀掉等待进程
        if [[ "$rpid" =~ ^[0-9]+$ ]] && [ "$rpid" != "$PPID" ]; then
            kill "$rpid" >/dev/null 2>&1 || true
        fi
        rm -f "${WORK_DIR}/nyx-sub-revoke.pid" "${WORK_DIR}/nyx-sub.deadline"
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
# 从 stdin 的 ss 输出中统计本地端口在给定清单内的已建立连接数 (纯函数, 供测试)
count_established_for_ports() {
    local ports="$*"
    awk -v ports=" $ports " '
        NR == 1 && $1 == "State" { next }
        {
            local_addr = $4
            n = split(local_addr, parts, ":")
            port = parts[n]
            if (index(ports, " " port " ") > 0) c++
        }
        END { print c + 0 }'
}

cmd_status() {
    panel_top "Nyx v${NYX_VERSION} 运行状态"
    if has_systemd; then
        for u in nyx-singbox nyx-argo-router nyx-cloudflared nyx-snell nyx-sudoku nyx-sub nyx-hy2-hop nyx-site mita; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${u}\.service"; then
                local st
                st=$(systemctl is-active "${u}.service" 2>/dev/null) || true
                [ -n "$st" ] || st="inactive"
                if [ "$st" = "active" ]; then
                    echo -e "${DIM}│${NC}  ${GREEN}●${NC} ${u}.service : ${GREEN}${st}${NC}"
                else
                    echo -e "${DIM}│${NC}  ${RED}●${NC} ${u}.service : ${RED}${st}${NC}"
                fi
            fi
        done
    fi
    if [ -f "${WORK_DIR}/nyx-sub.pid" ]; then
        local spid
        spid=$(cat "${WORK_DIR}/nyx-sub.pid" 2>/dev/null)
        if [[ "$spid" =~ ^[0-9]+$ ]] && kill -0 "$spid" 2>/dev/null; then
            local sub_ep sub_left
            sub_ep=$(sub_endpoint_label); sub_left=$(sub_remaining_label)
            echo -e "${DIM}│${NC}  ${YELLOW}▲${NC} 临时订阅服务 (PID:${spid}) : ${GREEN}运行中${sub_ep:+ ${sub_ep}} (限时自动关闭${sub_left:+, ${sub_left}})${NC}"
        fi
    fi
    if [ -f "${CONF_DIR}/opened_ports.list" ]; then
        echo -e "${DIM}│${NC}  ${CYAN}已放行端口:${NC} $(tr '\n' ' ' < "${CONF_DIR}/opened_ports.list")"
        if command -v ss >/dev/null 2>&1; then
            local conn_ports conn_count
            conn_ports=$(cut -d/ -f1 "${CONF_DIR}/opened_ports.list" 2>/dev/null | sort -u | tr '\n' ' ')
            conn_count=$(ss -tn state established 2>/dev/null | count_established_for_ports $conn_ports) || conn_count=""
            [ -n "$conn_count" ] && echo -e "${DIM}│${NC}  ${CYAN}当前连接:${NC} TCP 已建立 ${conn_count} 条 (已放行端口)"
        fi
    fi
    if [ -f "${CONF_DIR}/hy2_hop.conf" ]; then
        IFS=':' read -r sp ep tp < "${CONF_DIR}/hy2_hop.conf"
        echo -e "${DIM}│${NC}  ${CYAN}Hy2 端口跳跃:${NC} UDP ${sp}-${ep} -> ${tp}"
    fi
    if [ "$(resolve_sub_https)" = "1" ]; then
        if sub_ip_cert_valid; then
            local exp
            exp=$(openssl x509 -in "$(sub_ip_cert_file)" -noout -enddate 2>/dev/null | cut -d= -f2-)
            echo -e "${DIM}│${NC}  ${CYAN}订阅 HTTPS:${NC} $(sub_endpoint_label) IP 证书有效 (到期 ${exp})"
        else
            echo -e "${DIM}│${NC}  ${YELLOW}订阅 HTTPS:${NC} $(sub_endpoint_label) 证书缺失/过期, 将降级明文 HTTP"
        fi
    fi
    local saved_family
    saved_family=$(nyx_setting_get ADDR_FAMILY)
    [ -n "$saved_family" ] && echo -e "${DIM}│${NC}  ${CYAN}地址族:${NC} ${saved_family}"
    if [ "$(nyx_setting_get WARP_UNLOCK_ENABLED)" = "1" ]; then
        echo -e "${DIM}│${NC}  ${CYAN}WARP 解锁:${NC} 已开启 ($(warp_domain_desc))"
    fi
    if [ "$(nyx_setting_get REALITY_OWN_ENABLED)" = "1" ]; then
        echo -e "${DIM}│${NC}  ${CYAN}Reality 伪装:${NC} 自有域名 ($(nyx_setting_get REALITY_OWN_DOMAIN))"
    fi
    if [ "$(nyx_setting_get SAVE_IP_ENABLED)" = "1" ]; then
        panel_row "${CYAN}save-ip 出口救援:${NC} 已启用 (WARP 全局出站; nyx save-ip --off 恢复)"
    fi
    if [ "$(nyx_setting_get NAIVE_ENABLED)" = "1" ]; then
        local naive_port=""
        [ -f "${CONF_DIR}/ports.env" ] && naive_port=$(grep "^NAIVE=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
        echo -e "${DIM}│${NC}  ${CYAN}NaiveProxy:${NC} $(nyx_setting_get NAIVE_DOMAIN)${naive_port:+:${naive_port}} (TCP HTTP/2)"
    fi
    panel_bottom
}

# ------------------------------------------------------------------------------
# nyx doctor: 只读诊断 (不改配置/服务/防火墙, 不自动修复)
# ------------------------------------------------------------------------------
DOCTOR_PASS=0
DOCTOR_WARN=0
DOCTOR_FAIL=0
DOCTOR_START=0

doctor_report() {
    # $1=pass|warn|fail|info $2=文本
    case "$1" in
        pass) DOCTOR_PASS=$((DOCTOR_PASS + 1)); echo -e "  ${GREEN}[通过]${NC} $2" ;;
        warn) DOCTOR_WARN=$((DOCTOR_WARN + 1)); echo -e "  ${YELLOW}[警告]${NC} $2" ;;
        fail) DOCTOR_FAIL=$((DOCTOR_FAIL + 1)); echo -e "  ${RED}[失败]${NC} $2" ;;
        *) echo -e "  ${DIM}[信息]${NC} $2" ;;
    esac
}

doctor_has_systemd() { has_systemd; }

doctor_unit_state() {
    # 输出 active|inactive|missing|unknown; 只读查询
    local unit="$1"
    doctor_has_systemd || { echo "unknown"; return 0; }
    local state
    state=$(timeout 2 systemctl is-active "${unit}.service" 2>/dev/null || true)
    case "$state" in
        active|inactive|failed|activating|deactivating) echo "$state" ;;
        *)
            if [ -f "${NYX_SYSTEMD_DIR:-/etc/systemd/system}/${unit}.service" ]; then
                echo "inactive"
            else
                echo "missing"
            fi
            ;;
    esac
}

doctor_listen_snapshot() {
    # 输出 ss 监听快照; 无 ss 时输出空 (调用方降级为警告, 不误报失败)
    command -v ss >/dev/null 2>&1 || return 0
    timeout 2 ss -tuln 2>/dev/null || true
}

doctor_port_listening() {
    # $1=snapshot $2=port $3=tcp|udp
    printf '%s\n' "$1" | awk -v port=":$2" -v proto="$3" '
        $1 == proto {
            addr = $5
            if (substr(addr, length(addr) - length(port) + 1) == port) found = 1
        }
        END { exit !found }'
}

doctor_dns_probe() {
    # $1=domain $2=A|AAAA; 输出 "ok <数量> <毫秒>" 或 "fail 0 <毫秒>"; 只用系统解析器
    python3 - "$1" "$2" <<'PYEOF' 2>/dev/null
import signal, socket, sys, time
domain, family_name = sys.argv[1], sys.argv[2]
family = socket.AF_INET if family_name == "A" else socket.AF_INET6
start = time.monotonic()
def handler(signum, frame):
    raise TimeoutError()
try:
    signal.signal(signal.SIGALRM, handler)
    signal.setitimer(signal.ITIMER_REAL, 1.5)
    infos = socket.getaddrinfo(domain, None, family, socket.SOCK_STREAM)
    signal.setitimer(signal.ITIMER_REAL, 0)
    addrs = {item[4][0] for item in infos}
    elapsed = int((time.monotonic() - start) * 1000)
    if addrs:
        print(f"ok {len(addrs)} {elapsed}")
    else:
        print(f"fail 0 {elapsed}")
except Exception:
    elapsed = int((time.monotonic() - start) * 1000)
    print(f"fail 0 {elapsed}")
PYEOF
}

doctor_sni_probe() {
    # $1=domain; 输出 "ok <详情>" 或 "warn <详情>"; 不输出解析到的 IP
    python3 - "$1" <<'PYEOF' 2>/dev/null
import socket, ssl, sys, time
domain = sys.argv[1]
start = time.monotonic()
try:
    infos = socket.getaddrinfo(domain, 443, socket.AF_UNSPEC, socket.SOCK_STREAM)
    if not infos:
        raise OSError("no address")
    family, socktype, proto, _, sockaddr = infos[0]
    raw = socket.socket(family, socktype, proto)
    raw.settimeout(3)
    raw.connect(sockaddr)
    ctx = ssl.create_default_context()
    ctx.set_alpn_protocols(["h2", "http/1.1"])
    with ctx.wrap_socket(raw, server_hostname=domain) as tls:
        version = tls.version() or "unknown"
        alpn = tls.selected_alpn_protocol() or "none"
    elapsed = int((time.monotonic() - start) * 1000)
    detail = f"TLS={version} ALPN={alpn} 耗时={elapsed}ms"
    if version == "TLSv1.3" and alpn == "h2":
        print(f"ok {detail}")
    else:
        print(f"warn {detail} (Reality 伪装目标建议 TLS 1.3 + h2)")
except Exception as exc:
    print(f"warn 连接或证书校验未通过 ({type(exc).__name__})")
PYEOF
}

doctor_config_summary() {
    # 解析 singbox.json, 只输出协议/端口/DNS 等非敏感字段; 解析失败返回 1
    [ -f "${WORK_DIR}/singbox.json" ] || return 1
    python3 - "${WORK_DIR}/singbox.json" <<'PYEOF' 2>/dev/null
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
protocols = []
listen = []
sni = ""
hy2_port = ""
hy2_obfs = "0"
argo = "0"
tag_map = {
    "vless-reality-in": "Reality-Vision",
    "vless-reality-grpc-in": "Reality-gRPC",
    "anytls-in": "AnyTLS",
    "hy2-in": "Hysteria2",
    "tuic-in": "TUIC",
    "ss-in": "Shadowsocks",
    "naive-in": "NaiveProxy",
}
for ib in cfg.get("inbounds", []):
    tag = ib.get("tag", "")
    if tag.startswith("argo-"):
        argo = "1"
        continue
    name = tag_map.get(tag)
    if name and name not in protocols:
        protocols.append(name)
    port = ib.get("listen_port")
    listen_addr = str(ib.get("listen", ""))
    if isinstance(port, int) and listen_addr not in ("127.0.0.1", "::1"):
        proto = "udp" if ib.get("type") in ("hysteria2", "tuic") else "tcp"
        listen.append(f"{port}/{proto}")
        if ib.get("type") == "shadowsocks":
            listen.append(f"{port}/udp")
    if tag in ("vless-reality-in", "vless-reality-grpc-in"):
        sni = ib.get("tls", {}).get("server_name", "") or sni
    if tag == "hy2-in":
        hy2_port = str(port or "")
        hy2_obfs = "1" if ib.get("obfs", {}).get("type") == "salamander" else "0"
if argo == "1":
    protocols.append("Argo")
dns_types = ",".join(sorted({str(s.get("type", "")) for s in cfg.get("dns", {}).get("servers", []) if s.get("type")}))
direct_server = ""
direct_strategy = ""
for ob in cfg.get("outbounds", []):
    if ob.get("tag") == "direct":
        resolver = ob.get("domain_resolver", {})
        if isinstance(resolver, dict):
            direct_server = str(resolver.get("server", ""))
            direct_strategy = str(resolver.get("strategy", ""))
        break
warp_endpoint = "1" if any(e.get("tag") == "warp-out" for e in cfg.get("endpoints", [])) else "0"
fields = [
    ",".join(protocols), sni, dns_types, direct_server, direct_strategy,
    hy2_port, hy2_obfs, argo, warp_endpoint, ",".join(sorted(set(listen))),
]
print("|".join(fields))
PYEOF
}

doctor_addr_family() {
    # 优先用部署时保存的地址族; 无记录时只看本机 global 地址, 不外联探测
    local saved
    saved=$(nyx_setting_get ADDR_FAMILY)
    if [ -n "$saved" ]; then
        echo "$saved"
        return 0
    fi
    local has4=0 has6=0 addr
    if command -v ip >/dev/null 2>&1; then
        while read -r addr; do
            case "$addr" in
                127.*|10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*) ;;
                *.*.*.*) has4=1 ;;
            esac
        done <<EOF
$(ip -4 addr show scope global 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1)
EOF
        while read -r addr; do
            is_usable_ipv6 "$addr" && has6=1
        done <<EOF
$(ip -6 addr show scope global 2>/dev/null | awk '/inet6 / {print $2}' | cut -d/ -f1)
EOF
    fi
    if [ $has4 -eq 1 ] && [ $has6 -eq 1 ]; then echo "双栈 (IPv4 + IPv6)"
    elif [ $has6 -eq 1 ]; then echo "纯 IPv6 (无公网 IPv4)"
    elif [ $has4 -eq 1 ]; then echo "仅 IPv4 (无公网 IPv6)"
    else echo "未检测到公网地址"; fi
}

doctor_unit_memory_mb() {
    # 输出服务内存 MB; 读不到输出空
    doctor_has_systemd || return 0
    local bytes
    bytes=$(timeout 2 systemctl show "$1.service" -p MemoryCurrent --value 2>/dev/null || true)
    case "$bytes" in
        ''|*[!0-9]*) return 0 ;;
        *) echo $((bytes / 1024 / 1024)) ;;
    esac
}

doctor_elapsed() { echo $(( $(date +%s) - DOCTOR_START )); }

cmd_doctor() {
    local want_sni=0
    if [ $# -eq 1 ] && [ "$1" = "--sni" ]; then
        want_sni=1
    elif [ $# -ne 0 ]; then
        echo -e "${RED}参数无效: nyx doctor [--sni]${NC}" >&2
        echo "用法: nyx doctor          只读诊断 (含默认 DNS 体检)" >&2
        echo "      nyx doctor --sni    额外复检当前 Reality SNI 的 TLS 目标" >&2
        return 2
    fi

    DOCTOR_PASS=0; DOCTOR_WARN=0; DOCTOR_FAIL=0
    DOCTOR_START=$(date +%s)
    panel_top "Nyx v${NYX_VERSION} 只读诊断 (doctor)"
    echo -e "${DIM}│  只读检查: 不修改配置、服务与防火墙, 不自动修复。输出已遮蔽凭证与完整公网 IP。${NC}"

    local summary="" protocols="" sni="" dns_types="" direct_server="" direct_strategy=""
    local hy2_port="" hy2_obfs="0" argo_cfg="0" warp_endpoint="0" expected_listen=""
    local deployed=0
    [ -f "${CONF_DIR}/creds.env" ] && deployed=1
    [ -f "${WORK_DIR}/info.txt" ] && deployed=1

    if summary=$(doctor_config_summary); then
        deployed=1
        IFS='|' read -r protocols sni dns_types direct_server direct_strategy hy2_port hy2_obfs argo_cfg warp_endpoint expected_listen <<EOF
$summary
EOF
        doctor_report pass "sing-box 配置可解析; 已部署协议: ${protocols:-无 sing-box 入站}"
        if [ -x "${WORK_DIR}/sing-box" ]; then
            if timeout 3 "${WORK_DIR}/sing-box" check -c "${WORK_DIR}/singbox.json" >/dev/null 2>&1; then
                doctor_report pass "sing-box check 通过"
            else
                doctor_report fail "sing-box check 未通过; 下一步: 运行 ${WORK_DIR}/sing-box check -c ${WORK_DIR}/singbox.json 查看具体错误"
            fi
        else
            doctor_report warn "未找到 sing-box 可执行文件, 跳过配置校验; 下一步: 确认 ${WORK_DIR}/sing-box 是否存在"
        fi
    elif [ -f "${WORK_DIR}/singbox.json" ]; then
        doctor_report fail "sing-box 配置存在但无法解析; 下一步: 检查 JSON 语法, 或重新部署生成配置"
    elif [ $deployed -eq 1 ]; then
        doctor_report warn "未找到 sing-box 配置; 若只部署了独立协议可忽略, 否则下一步: 重新部署"
    else
        doctor_report fail "未检测到已部署配置; 下一步: 先运行 nyx install"
    fi

    # 由配置与 unit 文件推导应运行服务, 复用 expected_units 的判定
    reset_protocol_flags
    case ",${protocols}," in *",Reality-Vision,"*) P_REALITY_VISION=1 ;; esac
    case ",${protocols}," in *",Reality-gRPC,"*) P_REALITY_GRPC=1 ;; esac
    case ",${protocols}," in *",AnyTLS,"*) P_ANYTLS=1 ;; esac
    case ",${protocols}," in *",Hysteria2,"*) P_HY2=1 ;; esac
    case ",${protocols}," in *",TUIC,"*) P_TUIC=1 ;; esac
    case ",${protocols}," in *",Shadowsocks,"*) P_SS=1 ;; esac
    case ",${protocols}," in *",NaiveProxy,"*) P_NAIVE=1 ;; esac
    [ "$argo_cfg" = "1" ] && P_ARGO=1
    local unit_dir="${NYX_SYSTEMD_DIR:-/etc/systemd/system}"
    [ -f "${unit_dir}/nyx-snell.service" ] && P_SNELL=1
    [ -f "${unit_dir}/nyx-sudoku.service" ] && P_SUDOKU=1
    if [ -f "${unit_dir}/mita.service" ] || [ -f "${WORK_DIR}/mieru.json" ]; then P_MIERU=1; fi

    local units unit state
    units=$(expected_units)
    if [ -z "$units" ]; then
        [ $deployed -eq 1 ] && doctor_report warn "未推导出应运行服务; 下一步: 对照 nyx status 与部署方案"
    elif ! doctor_has_systemd; then
        doctor_report warn "当前环境无 systemd, 跳过服务状态检查; 应运行: ${units}; 下一步: 用进程列表人工确认服务在运行"
    else
        for unit in $units; do
            state=$(doctor_unit_state "$unit")
            if [ "$state" = "active" ]; then
                doctor_report pass "服务 ${unit} 运行中"
            else
                doctor_report fail "服务 ${unit} 状态为 ${state}; 下一步: systemctl status ${unit} 查看原因"
            fi
        done
    fi

    # 监听检查: 配置入站为失败级证据; 端口台账含订阅/ACME 临时端口, 只作警告
    local snapshot="" entry port proto missing=""
    snapshot=$(doctor_listen_snapshot)
    if [ -z "$snapshot" ]; then
        doctor_report warn "无法读取本机监听快照 (缺少 ss 或权限不足), 跳过端口监听检查; 下一步: 安装 iproute2 或以 root 运行后复检"
    else
        local old_ifs="$IFS"; IFS=','
        for entry in $expected_listen; do
            [ -n "$entry" ] || continue
            port="${entry%%/*}"; proto="${entry##*/}"
            doctor_port_listening "$snapshot" "$port" "$proto" || missing="${missing} ${entry}"
        done
        IFS="$old_ifs"
        # 独立协议端口来自 ports.env 台账
        local key
        for key in SNELL MIERU SUDOKU; do
            local flag_var="P_${key}"
            [ "${!flag_var:-0}" = "1" ] || continue
            port=""
            [ -f "${CONF_DIR}/ports.env" ] && port=$(grep "^${key}=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
            [[ "$port" =~ ^[0-9]+$ ]] || continue
            doctor_port_listening "$snapshot" "$port" tcp || missing="${missing} ${port}/tcp"
            if [ "$key" = "SNELL" ]; then
                doctor_port_listening "$snapshot" "$port" udp || missing="${missing} ${port}/udp"
            fi
        done
        if [ -n "$missing" ]; then
            doctor_report fail "以下已部署端口未监听:${missing}; 下一步: 先看对应服务状态与日志"
        elif [ -n "$expected_listen" ] || [ -n "$units" ]; then
            doctor_report pass "已部署协议端口均在本机监听"
        fi
        if [ -f "${CONF_DIR}/opened_ports.list" ]; then
            local sub_port="" stale=""
            [ -f "${CONF_DIR}/ports.env" ] && sub_port=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
            while IFS='/' read -r port proto; do
                [[ "$port" =~ ^[0-9]+$ ]] || continue
                [ "$port" = "$sub_port" ] && continue
                [ "$port" = "80" ] && continue
                case " ${missing} " in *" ${port}/${proto} "*) continue ;; esac
                doctor_port_listening "$snapshot" "$port" "$proto" || stale="${stale} ${port}/${proto}"
            done < "${CONF_DIR}/opened_ports.list"
            [ -n "$stale" ] && doctor_report warn "端口台账中有未监听记录:${stale}; 可能是订阅/证书临时端口或旧部署残留, 不单独判故障; 下一步: 节点正常可忽略, 异常时重新部署刷新台账"
        fi
    fi

    # Hy2 一致性
    if [ "${P_HY2:-0}" = "1" ]; then
        local obfs_setting
        obfs_setting=$(nyx_setting_get HY2_OBFS_ENABLED)
        if [ -n "$obfs_setting" ] && [ "$obfs_setting" != "$hy2_obfs" ]; then
            doctor_report warn "Hy2 混淆设置与配置不一致 (设置=${obfs_setting}, 配置=${hy2_obfs}); 下一步: 重新部署同步, 客户端需重新导入"
        else
            doctor_report pass "Hy2 配置一致 (UDP ${hy2_port:-未知}, salamander 混淆=$([ "$hy2_obfs" = "1" ] && echo 开 || echo 关))"
        fi
        if [ -f "${CONF_DIR}/hy2_hop.conf" ]; then
            local hop_start="" hop_end="" hop_target=""
            IFS=':' read -r hop_start hop_end hop_target < "${CONF_DIR}/hy2_hop.conf"
            if validate_hop_range "$hop_start" "$hop_end" && [ "$hop_target" = "$hy2_port" ]; then
                doctor_report pass "Hy2 端口跳跃区间有效 (UDP ${hop_start}-${hop_end} -> ${hop_target})"
                if doctor_has_systemd; then
                    state=$(doctor_unit_state nyx-hy2-hop)
                    [ "$state" = "active" ] || doctor_report warn "Hy2 跳跃规则服务状态为 ${state}; 重启后区间转发可能不恢复; 下一步: systemctl status nyx-hy2-hop 查看原因, 或重新部署"
                fi
            else
                doctor_report fail "Hy2 端口跳跃配置不一致 (区间 ${hop_start}-${hop_end} -> ${hop_target}, Hy2 端口 ${hy2_port:-未知}); 下一步: 重新部署 Hy2 跳跃"
            fi
        fi
    fi

    # Argo / WARP / IP 证书: 只报状态, 不显示域名与凭证
    if [ "${P_ARGO:-0}" = "1" ]; then
        if [ -f "${unit_dir}/nyx-cloudflared.service" ]; then
            doctor_report pass "Argo 隧道已配置 (域名已遮蔽)"
        else
            doctor_report warn "配置含 Argo 入站但未找到 cloudflared 服务文件; 下一步: 对照 nyx status"
        fi
    else
        doctor_report info "Argo 未启用"
    fi

    local warp_setting
    warp_setting=$(nyx_setting_get WARP_UNLOCK_ENABLED)
    if [ "$warp_setting" = "1" ]; then
        if [ -f "${CONF_DIR}/warp.env" ] && [ "$warp_endpoint" = "1" ]; then
            doctor_report pass "WARP 解锁已开启且配置存在 ($(warp_domain_desc); 不保证任一外部服务解锁结果)"
        else
            doctor_report warn "WARP 设置为开启但账户配置或出站端点缺失; 下一步: 重新部署或关闭 WARP"
        fi
    else
        doctor_report info "WARP 解锁未启用"
    fi

    if [ "$(nyx_setting_get SAVE_IP_ENABLED)" = "1" ]; then
        if [ "$warp_endpoint" = "1" ]; then
            doctor_report pass "save-ip 出口救援已启用 (WARP 全局出站; 只改出站, 不保证解锁结果)"
        else
            doctor_report warn "save-ip 设置为启用但 WARP 出站端点缺失; 下一步: nyx save-ip --off 后重新启用, 或重新部署"
        fi
    else
        doctor_report info "save-ip 出口救援未启用"
    fi

    doctor_reality_own
    doctor_naive

    if [ "$(resolve_sub_https)" = "1" ]; then
        local cert_file end_epoch now_epoch remain_days
        cert_file=$(sub_ip_cert_file)
        if [ -s "$cert_file" ] && command -v openssl >/dev/null 2>&1; then
            end_epoch=$(python3 - "$cert_file" <<'PYEOF' 2>/dev/null
import subprocess, sys
from datetime import datetime, timezone
out = subprocess.check_output(
    ["openssl", "x509", "-in", sys.argv[1], "-noout", "-enddate"],
    text=True, timeout=2)
value = out.strip().split("=", 1)[1]
dt = datetime.strptime(value, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=timezone.utc)
print(int(dt.timestamp()))
PYEOF
)
            now_epoch=$(date +%s)
            if [[ "$end_epoch" =~ ^[0-9]+$ ]]; then
                remain_days=$(( (end_epoch - now_epoch) / 86400 ))
                if [ "$end_epoch" -le "$now_epoch" ]; then
                    doctor_report fail "IP 证书已过期; 下一步: 重新部署续期, 期间订阅降级明文 HTTP"
                elif [ $remain_days -lt 1 ]; then
                    doctor_report warn "IP 证书剩余不足 1 天; 下一步: 确认自动续期, 或重新部署"
                else
                    doctor_report pass "IP 证书有效, 剩余约 ${remain_days} 天"
                fi
            else
                doctor_report warn "IP 证书存在但到期时间无法解析; 下一步: 检查证书文件"
            fi
        else
            doctor_report fail "订阅 HTTPS 已开启但 IP 证书缺失; 下一步: 重新部署签发, 期间优先 nyx qr 扫码"
        fi
    else
        doctor_report info "IP 证书加密订阅未启用"
    fi

    local family_label
    family_label=$(doctor_addr_family)

    # DNS 体检: 只用系统解析器, 不向外部 DoH 查询
    echo -e "${DIM}│${NC}  ${CYAN}DNS 体检${NC} (系统解析器)"
    if [ -n "$summary" ]; then
        doctor_report info "sing-box DNS 类型: ${dns_types:-未知}; direct 解析器: ${direct_server:-未知}; strategy: ${direct_strategy:-未知}"
    fi
    local resolv_file="${NYX_RESOLV_CONF:-/etc/resolv.conf}"
    local ns_count=0 ns_stub=0
    if [ -f "$resolv_file" ]; then
        ns_count=$(grep -cE '^[[:space:]]*nameserver[[:space:]]+' "$resolv_file" 2>/dev/null || true)
        grep -qE '^[[:space:]]*nameserver[[:space:]]+127\.0\.0\.53([[:space:]]|$)' "$resolv_file" 2>/dev/null && ns_stub=1
    fi
    case "$ns_count" in ''|*[!0-9]*) ns_count=0 ;; esac
    if [ "$ns_count" -eq 0 ]; then
        doctor_report fail "系统解析器未配置 nameserver; 下一步: 检查 ${resolv_file} 与机房 DNS"
    elif [ $ns_stub -eq 1 ]; then
        doctor_report pass "系统解析器已配置 (${ns_count} 个 nameserver, 含 systemd-resolved stub; 地址已遮蔽)"
    else
        doctor_report pass "系统解析器已配置 (${ns_count} 个 nameserver; 地址已遮蔽)"
    fi

    local dns_a_ok=0 dns_aaaa_ok=0 dns_total=0 domain family probe p_status p_count p_ms
    for domain in example.com www.microsoft.com; do
        for family in A AAAA; do
            if [ "$(doctor_elapsed)" -ge 10 ]; then
                doctor_report warn "DNS 体检接近时限, 跳过剩余解析测试; 下一步: 稍后重跑 nyx doctor, 持续超时查机房 DNS"
                break 2
            fi
            probe=$(doctor_dns_probe "$domain" "$family")
            read -r p_status p_count p_ms <<EOF
$probe
EOF
            dns_total=$((dns_total + 1))
            if [ "$p_status" = "ok" ]; then
                [ "$family" = "A" ] && dns_a_ok=$((dns_a_ok + 1)) || dns_aaaa_ok=$((dns_aaaa_ok + 1))
                doctor_report pass "DNS ${family} ${domain}: ${p_count} 个结果, ${p_ms}ms"
            elif [ "$family" = "AAAA" ] && case "$family_label" in *仅\ IPv4*) true ;; *) false ;; esac; then
                doctor_report info "DNS AAAA ${domain}: 无结果 (本机仅 IPv4, 属预期)"
            elif [ "$family" = "A" ] && case "$family_label" in *纯\ IPv6*) true ;; *) false ;; esac; then
                doctor_report info "DNS A ${domain}: 无结果 (本机纯 IPv6, 属预期)"
            else
                doctor_report warn "DNS ${family} ${domain}: 解析失败或超时 (${p_ms:-未知}ms); 下一步: 换时段复测, 持续失败检查系统解析器与机房 DNS"
            fi
        done
    done
    if [ $dns_total -gt 0 ] && [ $dns_a_ok -eq 0 ] && [ $dns_aaaa_ok -eq 0 ]; then
        doctor_report fail "系统 DNS 全部解析失败; 下一步: 检查 ${resolv_file}、systemd-resolved 与机房 DNS"
    elif { [ $dns_a_ok -eq 0 ] && case "$family_label" in *纯\ IPv6*) false ;; *) true ;; esac; } \
        || { [ $dns_aaaa_ok -eq 0 ] && case "$family_label" in *仅\ IPv4*) false ;; *) true ;; esac; }; then
        doctor_report warn "DNS 某一地址族无成功结果; 可能是本机地址族限制, 结合下方地址族判断; 下一步: 单栈机器可忽略, 双栈持续失败查解析器"
    fi

    if [ -n "$sni" ] && [ "$(doctor_elapsed)" -lt 11 ]; then
        probe=$(doctor_dns_probe "$sni" A)
        read -r p_status p_count p_ms <<EOF
$probe
EOF
        if [ "$p_status" = "ok" ]; then
            doctor_report pass "Reality SNI 域名 DNS A 解析正常 (${p_count} 个结果, ${p_ms}ms)"
        else
            doctor_report warn "Reality SNI 域名 DNS A 解析失败; 下一步: nyx doctor --sni 复检, 或更换 SNI"
        fi
    fi

    if [ $dns_a_ok -gt 0 ] && [ "$(doctor_elapsed)" -lt 11 ]; then
        local nx_domain="nyx-doctor-nonexistent-$$.example.com"
        probe=$(doctor_dns_probe "$nx_domain" A)
        read -r p_status p_count p_ms <<EOF
$probe
EOF
        if [ "$p_status" = "ok" ]; then
            doctor_report warn "不存在子域名也返回解析结果, 可能存在通配解析或 NXDOMAIN 改写; 仅作提示; 下一步: 节点正常可忽略, 异常时考虑更换解析器"
        else
            doctor_report pass "NXDOMAIN 行为未见异常"
        fi
    fi

    if [ $want_sni -eq 1 ]; then
        if [ -z "$sni" ]; then
            doctor_report warn "未配置 Reality SNI, 跳过 TLS 复检; 下一步: 若已部署 Reality, 重新部署或用 nyx sni 设置伪装域名"
        else
            probe=$(doctor_sni_probe "$sni")
            p_status="${probe%% *}"
            if [ "$p_status" = "ok" ]; then
                doctor_report pass "Reality SNI TLS 复检通过 (${probe#ok })"
            else
                doctor_report warn "Reality SNI TLS 复检未完全通过 (${probe#warn }); 下一步: 换时段复测或更换 SNI"
            fi
        fi
    fi

    # 系统时间同步: 只读; 未同步只警告 (TLS/Reality 对时间偏差敏感), 不自动改时间
    case "$(time_sync_state)" in
        synced)   doctor_report pass "系统时间已同步" ;;
        unsynced) doctor_report warn "系统时间未同步; 时间偏差可能影响 TLS/Reality 握手, 下一步: 检查 systemd-timesyncd/chrony 状态" ;;
        *)        doctor_report info "系统时间同步状态未知 (无可用本机来源, 不单独判故障)" ;;
    esac

    # 网络与资源
    case "$family_label" in
        *纯\ IPv6*) doctor_report pass "地址族: ${family_label}" ;;
        *未检测到*) doctor_report warn "地址族: ${family_label}; 下一步: 检查网卡与云厂商网络配置" ;;
        *) doctor_report pass "地址族: ${family_label}" ;;
    esac
    local cc
    cc=$(current_congestion_control)
    if bbr_supported; then
        if [ "$cc" = "bbr" ]; then
            doctor_report pass "BBR 已生效 (当前拥塞控制: bbr)"
        else
            doctor_report warn "内核支持 BBR 但当前拥塞控制为 ${cc:-未知}; 下一步: 重新部署应用网络调优"
        fi
    else
        doctor_report info "内核不支持 BBR 或无法确认 (当前拥塞控制: ${cc:-未知})"
    fi

    local mem_avail_mb disk_mb load1 svc_mem_total=0 svc_mem_known=0 mem_mb
    mem_avail_mb=$(awk '/^MemAvailable:/ {print int($2/1024); found=1; exit} END {if (!found) print 0}' \
        "${NYX_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null || echo 0)
    case "$mem_avail_mb" in ''|*[!0-9]*) mem_avail_mb=0 ;; esac
    disk_mb=$(preflight_disk_mb)
    load1=$(awk '{print $1}' "${NYX_LOADAVG_FILE:-/proc/loadavg}" 2>/dev/null || echo "未知")
    for unit in $units; do
        mem_mb=$(doctor_unit_memory_mb "$unit")
        if [[ "$mem_mb" =~ ^[0-9]+$ ]]; then
            svc_mem_total=$((svc_mem_total + mem_mb)); svc_mem_known=1
        fi
    done
    if [ $mem_avail_mb -gt 0 ] && [ $mem_avail_mb -lt 64 ]; then
        doctor_report warn "可用内存偏低: ${mem_avail_mb}MB; 磁盘可用 ${disk_mb}MB; 负载 ${load1}; 下一步: 关闭非必要服务或减少协议组合, 小内存优先方案 A"
    elif [ $disk_mb -gt 0 ] && [ $disk_mb -lt 500 ]; then
        doctor_report warn "磁盘可用偏低: ${disk_mb}MB; 可用内存 ${mem_avail_mb}MB; 负载 ${load1}; 下一步: 清理日志与旧备份, 保留至少 500MB 可用"
    else
        doctor_report pass "资源: 可用内存 ${mem_avail_mb}MB, 磁盘可用 ${disk_mb}MB, 负载 ${load1}"
    fi
    if [ $svc_mem_known -eq 1 ]; then
        doctor_report info "Nyx 服务内存占用合计约 ${svc_mem_total}MB"
    fi

    echo -e "${DIM}╰─ 汇总: 通过 ${DOCTOR_PASS} · 警告 ${DOCTOR_WARN} · 失败 ${DOCTOR_FAIL} · 耗时 $(doctor_elapsed)s${NC}"
    [ $DOCTOR_FAIL -eq 0 ]
}

cmd_sub_on() {
    local mins="${1:-15}"
    if ! [[ "$mins" =~ ^[0-9]+$ ]] || [ "$mins" -lt 1 ] || [ "$mins" -gt 1440 ]; then
        echo -e "${RED}参数无效: 分钟数需为 1-1440 的整数 (例: nyx sub-on 15)。${NC}"
        return 1
    fi
    if [ ! -f "${CONF_DIR}/ports.env" ] || [ ! -f "${CONF_DIR}/creds.env" ]; then
        echo -e "${RED}未检测到已部署的配置，请先执行安装。${NC}"
        return 1
    fi
    local sub_port sub_token timeout_sec
    sub_port=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" | tail -n 1 | cut -d= -f2)
    sub_token=$(grep "^SUB_TOKEN=" "${CONF_DIR}/creds.env" | tail -n 1 | cut -d= -f2)
    timeout_sec=$((mins * 60))
    if [ "$(resolve_sub_https)" = "1" ] && ! sub_ip_cert_valid; then
        echo -e "${YELLOW}警告：IP 证书不存在或已过期, 本次订阅降级明文 HTTP。建议优先 nyx qr 扫码, 或重跑部署续期证书。${NC}"
    fi
    start_sub_server "$sub_port" "$sub_token" "$timeout_sec"
    echo -e "${GREEN}✔ 订阅服务已开启 ($(sub_scheme))！端口: ${sub_port}，将在 ${mins} 分钟后自动关闭。${NC}"
    grep -E "^https?://|^clash://|^sub://" "${WORK_DIR}/info.txt" 2>/dev/null || true
    echo -e "${DIM}安全建议：导入完毕后请立即执行 nyx sub-off 关闭订阅端口。${NC}"
}

cmd_sub_off() {
    stop_sub_server
    echo -e "${GREEN}✔ 订阅服务已立即停止，且已撤回订阅端口的防火墙放行规则。${NC}"
}

# 配置备份: 打包 CONF_DIR (含凭证/端口/设置/标记/审计日志) + info.txt
# 备份包含节点凭证, 文件权限 600, 请妥善保管, 不要公开分享
cmd_backup() {
    local dest="${1:-}"
    if [ ! -d "$CONF_DIR" ] || [ ! -f "${CONF_DIR}/creds.env" ]; then
        echo -e "${RED}未检测到已部署的配置 (${CONF_DIR}/creds.env 不存在), 无可备份内容。${NC}"
        return 1
    fi
    local ts
    ts=$(date '+%Y%m%d-%H%M%S')
    if [ -z "$dest" ]; then
        dest="/root/nyx-backup-${ts}.tar.gz"
    elif [ -d "$dest" ]; then
        dest="${dest%/}/nyx-backup-${ts}.tar.gz"
    fi
    local stage
    stage=$(mktemp -d) || return 1
    mkdir -p "${stage}/etc-nyx"
    cp -a "${CONF_DIR}/." "${stage}/etc-nyx/" 2>/dev/null
    [ -f "${WORK_DIR}/info.txt" ] && cp -a "${WORK_DIR}/info.txt" "${stage}/info.txt"
    {
        echo "NYX_BACKUP_VERSION=${NYX_VERSION}"
        echo "NYX_BACKUP_TIME=$(date '+%Y-%m-%dT%H:%M:%S%z')"
        echo "NYX_BACKUP_HOST=$(hostname 2>/dev/null)"
    } > "${stage}/backup-meta.env"
    if tar -czf "$dest" -C "$stage" . 2>/dev/null; then
        chmod 600 "$dest" 2>/dev/null || true
        rm -rf "$stage"
        echo -e "${GREEN}✔ 配置备份完成: ${dest}${NC}"
        echo -e "${DIM}含节点凭证与订阅 Token, 请妥善保管; 恢复: nyx restore ${dest}${NC}"
        return 0
    fi
    rm -rf "$stage"
    echo -e "${RED}备份失败: 无法写入 ${dest} (检查路径与磁盘空间)。${NC}"
    return 1
}

# 从备份恢复配置: 先校验包完整性与条目安全性, 现有配置改名保留, 不自动重启
# 只读验包: 校验完整性/路径/必要文件, 只显示版本与时间, 不落盘不改配置
cmd_restore_check() {
    local src="${1:-}"
    if [ -z "$src" ] || [ ! -f "$src" ]; then
        echo -e "${RED}用法: nyx restore --check <备份文件.tar.gz>${NC}"
        return 1
    fi
    local listing
    if ! listing=$(tar -tzf "$src" 2>/dev/null); then
        echo -e "${RED}备份包损坏或不是有效的 tar.gz。${NC}"
        return 1
    fi
    if echo "$listing" | grep -qE '(^/|(^|/)\.\.(/|$))'; then
        echo -e "${RED}备份包含不安全路径条目, 不可恢复。${NC}"
        return 1
    fi
    if ! echo "$listing" | grep -q 'etc-nyx/creds.env' || ! echo "$listing" | grep -q 'backup-meta.env'; then
        echo -e "${RED}备份包缺少 etc-nyx/creds.env 或 backup-meta.env, 不是 Nyx 配置备份。${NC}"
        return 1
    fi
    local meta bver btime entries
    meta=$(tar -xzOf "$src" ./backup-meta.env 2>/dev/null || tar -xzOf "$src" backup-meta.env 2>/dev/null || true)
    bver=$(printf '%s\n' "$meta" | grep -m1 '^NYX_BACKUP_VERSION=' | cut -d= -f2- | tr -d '\r')
    btime=$(printf '%s\n' "$meta" | grep -m1 '^NYX_BACKUP_TIME=' | cut -d= -f2- | tr -d '\r')
    entries=$(printf '%s\n' "$listing" | grep -c .)
    echo -e "${GREEN}✔ 备份包校验通过${NC}: Nyx v${bver:-未知} · 备份时间 ${btime:-未知} · 条目 ${entries} 个"
    echo -e "${DIM}只读验包未修改任何配置; 恢复请运行 nyx restore ${src}${NC}"
    return 0
}

cmd_restore() {
    if [ "${1:-}" = "--check" ]; then
        shift
        cmd_restore_check "${1:-}"
        return $?
    fi
    local src="${1:-}"
    if [ -z "$src" ] || [ ! -f "$src" ]; then
        echo -e "${RED}用法: nyx restore [--check] <备份文件.tar.gz>${NC}"
        return 1
    fi
    local listing
    if ! listing=$(tar -tzf "$src" 2>/dev/null); then
        echo -e "${RED}备份包损坏或不是有效的 tar.gz, 已中止恢复。${NC}"
        return 1
    fi
    if echo "$listing" | grep -qE '(^/|(^|/)\.\.(/|$))'; then
        echo -e "${RED}备份包含不安全路径条目, 已中止恢复。${NC}"
        return 1
    fi
    if ! echo "$listing" | grep -q 'etc-nyx/creds.env' || ! echo "$listing" | grep -q 'backup-meta.env'; then
        echo -e "${RED}备份包缺少 etc-nyx/creds.env 或 backup-meta.env, 不是 Nyx 配置备份, 已中止。${NC}"
        return 1
    fi
    local stage
    stage=$(mktemp -d) || return 1
    if ! tar -xzf "$src" -C "$stage" 2>/dev/null || [ ! -f "${stage}/etc-nyx/creds.env" ]; then
        rm -rf "$stage"
        echo -e "${RED}备份包解压失败, 已中止恢复, 现有配置未改动。${NC}"
        return 1
    fi
    local ts
    ts=$(date '+%Y%m%d-%H%M%S')
    if [ -d "$CONF_DIR" ]; then
        mv -f "$CONF_DIR" "${CONF_DIR}.pre-restore-${ts}"
        echo -e "${DIM}现有配置已保留为 ${CONF_DIR}.pre-restore-${ts}${NC}"
    fi
    mkdir -p "$CONF_DIR" "$WORK_DIR"
    cp -a "${stage}/etc-nyx/." "${CONF_DIR}/"
    [ -f "${stage}/info.txt" ] && cp -a "${stage}/info.txt" "${WORK_DIR}/info.txt"
    chmod 700 "$CONF_DIR" 2>/dev/null || true
    chmod 600 "${CONF_DIR}"/*.env "${CONF_DIR}/audit.log" 2>/dev/null || true
    [ -f "${WORK_DIR}/info.txt" ] && chmod 600 "${WORK_DIR}/info.txt"
    rm -rf "$stage"
    echo -e "${GREEN}✔ 配置已恢复到 ${CONF_DIR}。${NC}"
    echo -e "${YELLOW}下一步: 运行 nyx install 并保留原端口与密钥重新部署 (二进制与服务按恢复的配置重建); 若本机服务仍在运行且仅恢复了设置, 可 nyx restart。${NC}"
    return 0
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
    echo -e "${CYAN}正在检查并更新已安装的核心组件 (锁定版本 + sha256 校验)...${NC}"
    local any_fail=0
    if [ -x "${WORK_DIR}/sing-box" ]; then
        local sb_ver="$PIN_SINGBOX_VER"
        echo -e "  Sing-box -> v${sb_ver} (下载校验中, 旧服务保持运行)..."
        if download_verified "https://github.com/SagerNet/sing-box/releases/download/v${sb_ver}/sing-box-${sb_ver}-${ARCH_SB}.tar.gz" \
                "${WORK_DIR}/sb.tar.gz" "$(pinned_sha256 sing-box "$ARCH_SB")" \
            && tar -xzf "${WORK_DIR}/sb.tar.gz" -C "$WORK_DIR" >/dev/null 2>&1 \
            && [ -x "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}/sing-box" ]; then
            cp -f "${WORK_DIR}/sing-box" "${WORK_DIR}/sing-box.bak" 2>/dev/null || true
            has_systemd && systemctl stop nyx-singbox.service >/dev/null 2>&1 || true
            mv -f "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}/sing-box" "${WORK_DIR}/sing-box"
            chmod +x "${WORK_DIR}/sing-box"
            has_systemd && systemctl start nyx-singbox.service >/dev/null 2>&1 || true
            sleep 2
            if has_systemd && ! systemctl is-active --quiet nyx-singbox.service; then
                echo -e "  ${RED}✗ Sing-box 新版本启动失败, 已回滚至上一版本。${NC}"
                mv -f "${WORK_DIR}/sing-box.bak" "${WORK_DIR}/sing-box" 2>/dev/null || true
                chmod +x "${WORK_DIR}/sing-box" 2>/dev/null || true
                systemctl start nyx-singbox.service >/dev/null 2>&1 || true
                any_fail=1
            else
                echo -e "  ${GREEN}✓ Sing-box 更新完成: $(${WORK_DIR}/sing-box version 2>/dev/null | head -n 1)${NC}"
            fi
        else
            echo -e "  ${RED}✗ Sing-box 下载/校验失败, 旧版本未受影响。${NC}"
            any_fail=1
        fi
        rm -rf "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}" "${WORK_DIR}/sb.tar.gz"
    fi
    if [ -x "${WORK_DIR}/cloudflared" ]; then
        echo -e "  Cloudflared -> ${PIN_CLOUDFLARED_VER} (下载校验中, 旧服务保持运行)..."
        if download_verified "https://github.com/cloudflare/cloudflared/releases/download/${PIN_CLOUDFLARED_VER}/cloudflared-${ARCH_CF}" \
                "${WORK_DIR}/cloudflared.new" "$(pinned_sha256 cloudflared "$ARCH_CF")"; then
            cp -f "${WORK_DIR}/cloudflared" "${WORK_DIR}/cloudflared.bak" 2>/dev/null || true
            has_systemd && systemctl stop nyx-cloudflared.service >/dev/null 2>&1 || true
            mv -f "${WORK_DIR}/cloudflared.new" "${WORK_DIR}/cloudflared"
            chmod +x "${WORK_DIR}/cloudflared"
            has_systemd && systemctl start nyx-cloudflared.service >/dev/null 2>&1 || true
            sleep 2
            if has_systemd && ! systemctl is-active --quiet nyx-cloudflared.service; then
                echo -e "  ${RED}✗ Cloudflared 新版本启动失败, 已回滚至上一版本。${NC}"
                mv -f "${WORK_DIR}/cloudflared.bak" "${WORK_DIR}/cloudflared" 2>/dev/null || true
                chmod +x "${WORK_DIR}/cloudflared" 2>/dev/null || true
                systemctl start nyx-cloudflared.service >/dev/null 2>&1 || true
                any_fail=1
            else
                echo -e "  ${GREEN}✓ Cloudflared 更新完成${NC}"
            fi
        else
            echo -e "  ${RED}✗ Cloudflared 下载/校验失败, 旧版本未受影响。${NC}"
            any_fail=1
        fi
    fi
    [ $any_fail -eq 0 ] || return 1
    return 0
}

cmd_switch_outbound() {
    if [ ! -f "${WORK_DIR}/singbox.json" ]; then
        echo -e "${RED}未检测到 Sing-box 配置文件。${NC}"
        return 1
    fi
    panel_top "切换 Sing-box 出站 IP 优先级"
    echo -e "${DIM}│${NC}  ${YELLOW}1.${NC} prefer_ipv4 ${DIM}(IPv4 优先，常规推荐)${NC}"
    echo -e "${DIM}│${NC}  ${YELLOW}2.${NC} prefer_ipv6 ${DIM}(IPv6 优先，部分机器可改善流媒体风控)${NC}"
    echo -e "${DIM}│${NC}  ${YELLOW}3.${NC} ipv4_only   ${DIM}(强制仅走 IPv4 出站)${NC}"
    panel_bottom
    local ch=""
    prompt_read "请选择 [1-3]: " ch
    local strat="prefer_ipv4"
    case "$ch" in
        2) strat="prefer_ipv6" ;;
        3) strat="ipv4_only" ;;
        *) strat="prefer_ipv4" ;;
    esac
    local sw_ip sw_ipv6 sw_norm
    sw_ip=$(get_server_ip); sw_ipv6=$(get_server_ipv6)
    sw_norm=$(normalize_outbound_strategy "$strat" "$sw_ip" "$sw_ipv6")
    if [ "$sw_norm" != "$strat" ]; then
        echo -e "${YELLOW}提示：本机为$(addr_family_label "$sw_ip" "$sw_ipv6")，出站策略 ${strat} 不可用，已自动调整为 ${sw_norm}。${NC}"
        strat="$sw_norm"
    fi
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
    echo -e "${GREEN}✔ 出站优先级已切换为: ${strat}${NC}"
}

cmd_uninstall() {
    echo -e "${YELLOW}开始卸载 Nyx...${NC}"
    local cleaned="" retained="" failed=""

    # 先读安装标记 (删 CONF_DIR 前)
    local acme_by_nyx acme_domain deps_installed warp_existed=0
    [ -f "${CONF_DIR}/warp.env" ] && warp_existed=1
    local ip_cert_ip
    acme_by_nyx=$(manifest_get "ACME_INSTALLED_BY_NYX")
    acme_domain=$(manifest_get "ACME_DOMAIN")
    ip_cert_ip=$(manifest_get "IP_CERT_IP")
    local reality_own_domain
    reality_own_domain=$(manifest_get "REALITY_OWN_DOMAIN")
    local naive_domain
    naive_domain=$(manifest_get "NAIVE_DOMAIN")
    deps_installed=$(manifest_get "DEPS_INSTALLED")

    stop_all_services
    stop_sub_server
    rollback_all_firewall_ports
    cleaned="${cleaned}\n  - systemd 服务与进程 (含 nyx-hy2-hop, nyx-site 本机静态站)"
    [ -n "$reality_own_domain" ] && cleaned="${cleaned}\n  - Reality 自有域名证书与静态站文件 (随工作目录删除; 域名 DNS 记录请自行删除)"
    if [ -n "$naive_domain" ] && [ "$naive_domain" != "$reality_own_domain" ] && [ "$naive_domain" != "$acme_domain" ]; then
        cleaned="${cleaned}\n  - NaiveProxy 独立域名证书文件 (随工作目录删除; 域名 DNS 记录请自行删除)"
    fi
    if [ -n "$NYX_FW_ROLLBACK_FAILED" ]; then
        failed="${failed}\n  - 防火墙规则残留:${NYX_FW_ROLLBACK_FAILED} (手动: iptables -D INPUT -p <协议> --dport <端口> -j ACCEPT)"
    else
        cleaned="${cleaned}\n  - 防火墙放行规则与 Hy2 跳跃 DNAT (按台账回滚并校验)"
    fi

    if command -v dpkg >/dev/null 2>&1 && dpkg -s mita >/dev/null 2>&1; then
        if dpkg -r mita >/dev/null 2>&1 && ! dpkg -s mita >/dev/null 2>&1; then
            cleaned="${cleaned}\n  - mita 系统包"
        else
            failed="${failed}\n  - mita 系统包卸载失败 (手动: dpkg -r mita)"
        fi
    fi

    # acme.sh: Nyx 安装则整清 (含续期 cron), 用户原有则只清 Nyx 域名项
    if [ -d /root/.acme.sh ]; then
        if [ "$acme_by_nyx" = "1" ]; then
            crontab -l 2>/dev/null | grep -v "acme.sh" | crontab - 2>/dev/null || true
            rm -rf /root/.acme.sh
            cleaned="${cleaned}\n  - acme.sh 本体、证书与续期 cron (Nyx 安装)"
        elif [ -n "$acme_domain" ] || [ -n "$ip_cert_ip" ] || [ -n "$reality_own_domain" ] || [ -n "$naive_domain" ]; then
            [ -n "$acme_domain" ] && rm -rf "/root/.acme.sh/${acme_domain}" "/root/.acme.sh/${acme_domain}_ecc"
            [ -n "$ip_cert_ip" ] && rm -rf "/root/.acme.sh/${ip_cert_ip}" "/root/.acme.sh/${ip_cert_ip}_ecc"
            [ -n "$reality_own_domain" ] && rm -rf "/root/.acme.sh/${reality_own_domain}" "/root/.acme.sh/${reality_own_domain}_ecc"
            # 独立 Naive 域名 acme 记录一并清, 否则孤儿续期 cron 定期绑 80
            if [ -n "$naive_domain" ] && [ "$naive_domain" != "$reality_own_domain" ] && [ "$naive_domain" != "$acme_domain" ]; then
                rm -rf "/root/.acme.sh/${naive_domain}" "/root/.acme.sh/${naive_domain}_ecc"
            fi
            retained="${retained}\n  - 用户原有 acme.sh (已仅删除 Nyx 域名/IP 证书目录, 续期条目随证书目录失效)"
        else
            retained="${retained}\n  - /root/.acme.sh (无 Nyx 安装标记, 未动)"
        fi
    fi

    # sysctl: 有快照还原运行时值, 无快照如实说明
    if restore_sysctl; then
        cleaned="${cleaned}\n  - 内核调优运行时参数 (已按部署前快照还原)"
    else
        retained="${retained}\n  - 内核调优运行时参数无部署前快照, 将在重启后恢复系统默认"
    fi

    [ $warp_existed -eq 1 ] && cleaned="${cleaned}\n  - WARP 账户配置 (${CONF_DIR}/warp.env, 随配置目录删除; Cloudflare 侧免费账户无本地残留)"
    if [ -f "${CONF_DIR}/audit.log" ]; then
        local audit_copy="/root/nyx-audit-$(date '+%Y%m%d-%H%M%S').log"
        if cp -a "${CONF_DIR}/audit.log" "$audit_copy" 2>/dev/null; then
            chmod 600 "$audit_copy" 2>/dev/null || true
            retained="${retained}\n  - 防火墙变更审计日志副本 ${audit_copy} (原 ${CONF_DIR}/audit.log 随配置目录删除, 副本供核对回滚, 可自行删除)"
        else
            retained="${retained}\n  - 防火墙变更审计日志 ${CONF_DIR}/audit.log 随配置目录删除 (副本保存失败)"
        fi
    fi
    rm -f /etc/systemd/system/mita.service.d/nyx-restart.conf
    rmdir /etc/systemd/system/mita.service.d 2>/dev/null || true
    rm -rf "$WORK_DIR" "$CONF_DIR" "$WEB_ROOT" "$SYSCTL_CONF" /etc/mita /var/run/mita /var/cache/mita "$BIN_LINK" "${BIN_LINK}.bak"
    sysctl --system >/dev/null 2>&1 || true
    cleaned="${cleaned}\n  - ${WORK_DIR} ${CONF_DIR} ${WEB_ROOT} ${SYSCTL_CONF} ${BIN_LINK}"

    [ -n "$deps_installed" ] && retained="${retained}\n  - 系统依赖包 (${deps_installed}) 与系统共享, 未删除"
    retained="${retained}\n  - systemd journal 历史日志 (可自行 journalctl --vacuum-time=1d)"
    retained="${retained}\n  - 云厂商安全组放行规则 (Nyx 无法感知, 请手动回收)"
    retained="${retained}\n  - 客户端已导入的节点配置 (请在设备上删除)"

    echo -e "\n${BOLD}卸载报告${NC}"
    echo -e "${GREEN}已清理:${NC}${cleaned}"
    echo -e "${YELLOW}保留项 (及原因):${NC}${retained}"
    if [ -n "$failed" ]; then
        echo -e "${RED}清理失败:${NC}${failed}"
        exit 1
    fi
    echo -e "${GREEN}✔ 卸载完成。${NC}"
    exit 0
}

# 本次所选协议对应的 systemd unit 清单 (健康检查只查这些, 不误报残留)
expected_units() {
    local units=""
    if [ $(( ${P_REALITY_VISION:-0} + ${P_HY2:-0} + ${P_ARGO:-0} + ${P_TUIC:-0} + ${P_ANYTLS:-0} + ${P_REALITY_GRPC:-0} + ${P_SS:-0} + ${P_NAIVE:-0} )) -gt 0 ]; then
        units="${units} nyx-singbox"
    fi
    [ "${P_ARGO:-0}" = "1" ] && units="${units} nyx-argo-router nyx-cloudflared"
    [ "${P_SNELL:-0}" = "1" ] && units="${units} nyx-snell"
    [ "${P_SUDOKU:-0}" = "1" ] && units="${units} nyx-sudoku"
    [ "${P_MIERU:-0}" = "1" ] && units="${units} mita"
    [ "$(nyx_setting_get REALITY_OWN_ENABLED)" = "1" ] && units="${units} nyx-site"
    echo "${units# }"
}

# 部署时清理未选协议的残留: nyx-* unit 属 Nyx 命名空间可直接清;
# mita 系统包仅当安装标记证明为 Nyx 安装时才卸载, 用户自有不动
cleanup_unselected_residuals() {
    local unit_dir="${NYX_SYSTEMD_DIR:-/etc/systemd/system}"
    local cleaned=""
    local pair flag unit
    for pair in "P_SNELL:nyx-snell" "P_SUDOKU:nyx-sudoku" "P_ARGO:nyx-cloudflared" "P_ARGO:nyx-argo-router"; do
        flag="${pair%%:*}"; unit="${pair##*:}"
        if [ "${!flag:-0}" != "1" ] && [ -f "${unit_dir}/${unit}.service" ]; then
            if has_systemd; then
                systemctl stop "${unit}.service" >/dev/null 2>&1 || true
                systemctl disable "${unit}.service" >/dev/null 2>&1 || true
            fi
            rm -f "${unit_dir}/${unit}.service"
            cleaned="${cleaned} ${unit}"
        fi
    done
    if [ "${P_MIERU:-0}" != "1" ]; then
        rm -f "${unit_dir}/mita.service.d/nyx-restart.conf"
        rmdir "${unit_dir}/mita.service.d" 2>/dev/null || true
        if [ "$(manifest_get MITA_INSTALLED_BY_NYX)" = "1" ] \
            && command -v dpkg >/dev/null 2>&1 && dpkg -s mita >/dev/null 2>&1; then
            if has_systemd; then
                systemctl stop mita >/dev/null 2>&1 || true
                systemctl disable mita >/dev/null 2>&1 || true
            fi
            if dpkg -r mita >/dev/null 2>&1; then
                manifest_set "MITA_INSTALLED_BY_NYX" "0"
                cleaned="${cleaned} mita(系统包)"
            else
                echo -e "${YELLOW}警告：未选 Mieru 但 mita 系统包卸载失败, 可手动 dpkg -r mita。${NC}"
            fi
        fi
    fi
    if [ -n "$cleaned" ]; then
        has_systemd && systemctl daemon-reload >/dev/null 2>&1 || true
        echo -e "${DIM}已清理未选协议残留:${cleaned}${NC}"
        audit_log "cleanup-residual${cleaned}"
    fi
}

reset_protocol_flags() {
    P_REALITY_VISION=0; P_HY2=0; P_ARGO=0; P_TUIC=0; P_ANYTLS=0
    P_REALITY_GRPC=0; P_SNELL=0; P_MIERU=0; P_SUDOKU=0; P_SS=0; P_NAIVE=0
}

apply_protocol_selection() {
    reset_protocol_flags
    local sel="$1"
    local upper
    upper=$(echo "$sel" | tr '[:lower:]' '[:upper:]' | tr ',' ' ')
    local cnt=0
    case "$upper" in
        A) P_REALITY_VISION=1; P_ARGO=1; cnt=2 ;;
        B) P_REALITY_VISION=1; P_ANYTLS=1; P_ARGO=1; cnt=3 ;;
        C) P_REALITY_VISION=1; P_ANYTLS=1; P_HY2=1; cnt=3 ;;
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
                    11) P_NAIVE=1; cnt=$((cnt+1)) ;;
                esac
            done
            ;;
    esac
    # NAIVE 显式开关优先级高于协议选择: 1 叠加方案 A/B/C, 0 压过编号 11
    if [ "${NAIVE:-}" = "1" ] && [ "$P_NAIVE" = "0" ]; then
        P_NAIVE=1; cnt=$((cnt+1))
    elif [ "${NAIVE:-}" = "0" ] && [ "$P_NAIVE" = "1" ]; then
        P_NAIVE=0; cnt=$((cnt-1))
    fi
    return $([ $cnt -gt 0 ] && echo 0 || echo 1)
}

warn_modern_protocols() {
    if [ "$P_NAIVE" = "1" ]; then
        echo -e "\n${YELLOW}▲ NaiveProxy 客户端边界提示：${NC}"
        echo -e "  ${DIM}启用代价: 必须有自有域名与正式证书, 走随机高位端口 (443 留给 Reality, 非 443 伪装弱一截仍为真 TLS+h2), UDP 经 UoT 转发。${NC}"
        echo -e "  ${CYAN}· 支持: Shadowrocket >=2.2.79; Mihomo 内核 >=v1.19.36 (用独立订阅 clash-naive.yaml)${NC}"
        echo -e "  ${CYAN}· 不支持: Clash Verge Rev 当前捆绑内核 (导入含 Naive 的订阅会整份校验失败, 需等其升核); FlClash 官方版未提 Naive 支持; Surge 不支持${NC}"
        echo -e "  ${GREEN}✔ Naive 节点只进独立订阅 clash-naive.yaml, 主订阅 clash.yaml 不含 Naive, 现有客户端订阅零影响。${NC}"
    fi
    if [ $((P_ANYTLS + P_MIERU + P_SUDOKU)) -gt 0 ]; then
        echo -e "\n${YELLOW}▲ 客户端版本兼容提示：${NC}"
        echo -e "  ${DIM}你已选择现代新协议 (AnyTLS / Mieru / Sudoku)，需要客户端内核支持：${NC}"
        echo -e "  ${CYAN}· 安卓 Clash Meta (CMFA) v2.11+ (内置 Mihomo 1.19+)${NC}"
        echo -e "  ${CYAN}· Clash Verge Rev / FlClash / Shadowrocket v2.2.80+ / v2rayN (Sing-box 1.12+)${NC}"
        echo -e "  ${GREEN}✔ Nyx 将同步输出剔除新协议的 clash-legacy.yaml，供旧版安卓 Clash Meta 平滑导入。${NC}"
    fi
}

# ------------------------------------------------------------------------------
# 交互式部署向导（支持 AUTO_MODE=1 全自动无交互，支持 SNI="auto" 自动优选）
# ------------------------------------------------------------------------------
# 问 Naive 域名是否同时用于 Reality 伪装: $1=域名 $2=提问文案 $3=1 时同步 SNI
ask_share_reality() {
    local share_in=""
    prompt_read "$2" share_in
    if [[ ! "${share_in:-Y}" =~ ^[Nn]$ ]]; then
        REALITY_DOMAIN="$1"
        if [ "${3:-0}" = "1" ]; then
            REALITY_FALLBACK_SNI="www.microsoft.com"
            REALITY_SNI="$1"
        fi
    else
        REALITY_DOMAIN="none"
    fi
}

interactive_wizard() {
    if [ "$AUTO_MODE" = "1" ] || [ -n "$PROTOCOLS" ]; then
        preflight_check
        VPS_MODE="${VPS_MODE:-1}"
        PROTOCOLS="${PROTOCOLS:-A}"
        apply_protocol_selection "$PROTOCOLS" || apply_protocol_selection "A"
        CERT_MODE="${CERT_MODE:-self}"
        PREFER_443="${PREFER_443:-0}"
        KEEP_CREDS="${KEEP_CREDS:-1}"
        # 端口硬错误先于提问校验: 冲突直接中止, 不让用户白答自有域名问题
        if ! validate_ports_early; then
            echo -e "\n${RED}端口指定有误, 已中止部署 (未改动现有节点配置)。请按上方原因调整 SUB_PORT/NAIVE_PORT 后重试。${NC}"
            return 1
        fi
        # 自有域名一次提问喂 Reality 伪装与 NaiveProxy: 任一域名预设不问,
        # 靠解析优先级沿用; 无人值守不阻塞。只选 Reality 时提问与此前一致;
        # 选了 Naive 且已有保存域名时不问, 直接沿用 (存量机升级零打扰)。
        if [ -z "$REALITY_DOMAIN" ] && [ -z "$NAIVE_DOMAIN" ] && [ "$AUTO_MODE" = "1" ] && [ -t 0 ] \
            && [ $((P_REALITY_VISION + P_REALITY_GRPC + P_NAIVE)) -gt 0 ]; then
            local own_in="" own_dom=""
            if [ "$P_NAIVE" = "0" ]; then
                echo -e "\n${CYAN}Reality 自有域名伪装 (可选, 默认关): 有自有域名并已解析到本机时, 伪装目标可用自己的域名与证书, SNI/证书/IP 自洽; 无域名直接回车跳过, 走借用 SNI。${NC}"
                prompt_read "是否启用自有域名伪装? [y/N] (默认 N): " own_in
                if [[ "${own_in:-N}" =~ ^[Yy]$ ]]; then
                    prompt_read "请输入已解析到本机的域名 (例如 node.example.com): " own_dom
                    [ -n "$own_dom" ] && REALITY_DOMAIN="$own_dom"
                fi
            else
                local saved_dom=""
                if [ "${KEEP_CREDS:-1}" = "1" ]; then
                    saved_dom=$(nyx_setting_get "NAIVE_DOMAIN")
                    [ -n "$saved_dom" ] || saved_dom=$(nyx_setting_get "REALITY_OWN_DOMAIN")
                fi
                if [ -z "$saved_dom" ]; then
                    echo -e "\n${CYAN}NaiveProxy 必须有自有域名并已解析到本机 (仅 DNS, 不要开 CDN 代理), 证书/DNS 全自动, 失败只跳过 Naive 不阻断其余协议; 无域名选 N 跳过。${NC}"
                    prompt_read "是否提供自有域名启用 NaiveProxy? [Y/n] (默认 Y): " own_in
                    if [[ ! "${own_in:-Y}" =~ ^[Nn]$ ]]; then
                        prompt_read "请输入已解析到本机的域名 (例如 node.example.com): " own_dom
                        if [ -n "$own_dom" ]; then
                            NAIVE_DOMAIN="$own_dom"
                            if [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ]; then
                                ask_share_reality "$own_dom" "是否同时用于 Reality 自有域名伪装? [Y/n] (默认 Y): " 0
                            fi
                        fi
                    fi
                fi
            fi
        fi
        if [ -n "$REALITY_DOMAIN" ] && [ "$REALITY_DOMAIN" != "none" ] && [ "$REALITY_DOMAIN" != "0" ]; then
            # 失败回退目标: 显式 SNI (非 auto) 优先, 否则默认借用域名
            if [ -n "${REALITY_SNI:-}" ] && [ "$REALITY_SNI" != "auto" ]; then
                REALITY_FALLBACK_SNI="$REALITY_SNI"
            else
                REALITY_FALLBACK_SNI="www.microsoft.com"
            fi
            REALITY_SNI="$REALITY_DOMAIN"
        elif [ "${REALITY_SNI:-}" = "auto" ]; then
            install_deps
            write_sni_scanner
            python3 "${WORK_DIR}/sni_scanner.py" --mode curated --top 3 --out "${WORK_DIR}/sni_results.json" >/dev/null 2>&1 || true
            local best_sni
            best_sni=$(python3 -c "import json; d=json.load(open('${WORK_DIR}/sni_results.json')); print(d[0]['domain'] if d else '')" 2>/dev/null || echo "")
            REALITY_SNI="${best_sni:-www.microsoft.com}"
        else
            REALITY_SNI="${REALITY_SNI:-www.microsoft.com}"
        fi
        ENABLE_ECH="${ENABLE_ECH:-0}"
        PREFER_443="${PREFER_443:-0}"
        ENABLE_TFO="${ENABLE_TFO:-0}"
        OUTBOUND_STRATEGY="${OUTBOUND_STRATEGY:-prefer_ipv4}"
        SUB_TIMEOUT="${SUB_TIMEOUT:-900}"
        KEEP_CREDS="${KEEP_CREDS:-1}"
        # HY2_HOP_RANGE / HY2_OBFS / WARP_UNLOCK 未设置时在 deploy_all 按现状态解析
        return 0
    fi

    clear
    print_banner
    # 部署前体检在清屏后打印, 确保选方案前看得见 (只读; NYX_SKIP_PREFLIGHT=1 跳过)
    preflight_check
    echo ""

    if [ -f "${CONF_DIR}/creds.env" ]; then
        local keep_in=""
        prompt_read "检测到历史 Nyx 配置，是否保留原端口与密钥(免重复导入客户端)? [Y/n] (默认 Y): " keep_in
        [[ "${keep_in:-Y}" =~ ^[Nn]$ ]] && KEEP_CREDS="0" || KEEP_CREDS="1"
    else
        KEEP_CREDS="1"
    fi

    # 1. 服务器网络类型
    echo -e "\n${BRAND}${BOLD}[步骤 1/5]${NC} ${BOLD}服务器网络类型${NC}"
    echo -e "  ${YELLOW}1.${NC} 独立公网 IP VPS ${DIM}(默认，常规 VPS 选此项)${NC}"
    echo -e "  ${YELLOW}2.${NC} NAT VPS ${DIM}(仅保留 Argo + IPv6 节点，不空跑多余直连进程)${NC}"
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
    echo -e "\n${BRAND}${BOLD}[步骤 2/5]${NC} ${BOLD}请选择要安装的协议组合${NC}"
    echo -e "  ${GREEN}A.${NC} ${BOLD}全平台高稳纯 TCP 组合 ${GREEN}(默认推荐)${NC}"
    echo -e "     ${DIM}└─ VLESS-Reality-Vision + Argo三路径(VMess/VLESS/Trojan) · 兼容主流新老客户端${NC}"
    echo -e "  ${CYAN}B.${NC} ${BOLD}现代双 TCP 抗特征组合${NC}"
    echo -e "     ${DIM}└─ VLESS-Reality-Vision + AnyTLS(动态随机填充) + Argo三路径 · 附带老版兼容订阅${NC}"
    echo -e "  ${YELLOW}C.${NC} ${BOLD}极简直连 + 可选加速组合${NC}"
    echo -e "     ${DIM}└─ VLESS-Reality-Vision + AnyTLS + Hysteria2(可选UDP加速，受移动网络策略影响)${NC}"
    echo -e "  ${YELLOW}D.${NC} ${BOLD}自定义逐项多选${NC} ${DIM}(从 11 种协议中按需自由勾选)${NC}"
    local preset=""
    prompt_read "请选择方案 [A/B/C/D] (默认 A): " preset
    preset=$(echo "${preset:-A}" | tr '[:lower:]' '[:upper:]')

    if [ "$preset" = "D" ]; then
        echo -e "\n${CYAN}--- 可选协议清单 (输入序号，用空格分隔，例如: 1 3 5) ---${NC}"
        echo -e "  ${YELLOW}1.${NC} VLESS-Reality-Vision  ${DIM}(TCP 主力抗封锁，免证书，最推荐)${NC}"
        echo -e "  ${YELLOW}2.${NC} Hysteria2             ${DIM}(QUIC/UDP 可选加速，受部分移动网络 UDP 策略影响)${NC}"
        echo -e "  ${YELLOW}3.${NC} Argo 三路径隧道       ${DIM}(VMess-WS + VLESS-WS + Trojan-WS，支持固定/临时隧道)${NC}"
        echo -e "  ${YELLOW}4.${NC} TUIC v5               ${DIM}(QUIC + BBR + 0-RTT，低延迟 UDP 可选)${NC}"
        echo -e "  ${YELLOW}5.${NC} AnyTLS                ${DIM}(单机动态随机 Padding 抗特征 TCP 协议，需新版内核)${NC}"
        echo -e "  ${YELLOW}6.${NC} VLESS-Reality-gRPC    ${DIM}(Reality 多路复用模式)${NC}"
        echo -e "  ${YELLOW}7.${NC} Snell v4 双栈         ${DIM}(独立进程，Surge / Clash Verge / Mihomo 专属)${NC}"
        echo -e "  ${YELLOW}8.${NC} Mieru (TCP)           ${DIM}(独立进程，高隐蔽强抗 DPI 协议，需 Mihomo 内核)${NC}"
        echo -e "  ${YELLOW}9.${NC} Sudoku                ${DIM}(独立进程，AEAD + 动态填充，Mihomo 原生)${NC}"
        echo -e " ${YELLOW}10.${NC} Shadowsocks           ${DIM}(轻量级原生加密，IPv6/双栈备用)${NC}"
        echo -e " ${YELLOW}11.${NC} NaiveProxy            ${DIM}(TCP HTTP/2, 必须有自有域名; 也可 NAIVE=1 叠加方案 A/B/C)${NC}"
        while true; do
            local choices=""
            prompt_read "请输入要安装的协议编号 (空格分隔，默认 1 3): " choices
            choices="${choices:-1 3}"
            if apply_protocol_selection "$choices"; then break; fi
            echo -e "${RED}未识别到有效编号，请重新输入！${NC}"
        done
    else
        apply_protocol_selection "$preset" || apply_protocol_selection "A"
    fi

    warn_modern_protocols

    # 3. 证书模式与伪装域名优选
    echo -e "\n${BRAND}${BOLD}[步骤 3/5]${NC} ${BOLD}证书与伪装域名配置${NC}"
    CERT_MODE="self"
    if [ $((P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ]; then
        echo -e "  ${GREEN}1.${NC} 零配置自签名证书 ${DIM}(无需域名，开箱即用)${NC}"
        echo -e "  ${YELLOW}2.${NC} 自有域名申请 ACME 正式证书 ${DIM}(需域名已解析到本机且 80 端口空闲，免跳过验证)${NC}"
        local cm_in=""
        prompt_read "请选择 AnyTLS/Hysteria2/TUIC 证书模式 [1-2] (默认 1): " cm_in
        if [ "${cm_in:-1}" = "2" ]; then
            local dom_in=""
            prompt_read "请输入已解析到本 VPS 的域名 (例如 node.example.com): " dom_in
            if [ -n "$dom_in" ]; then
                CERT_MODE="acme"
                ACME_DOMAIN="$dom_in"
            fi
        fi
    fi

    # 自有域名一次提问喂 Reality 伪装与 NaiveProxy; 只选 Reality 时与此前
    # 一致 (可选默认关, 选关走借用 SNI), 只选 Naive 时不出现 Reality 字样。
    local own_saved="" own_default="N"
    if [ "$VPS_MODE" != "1" ] && [ "$P_NAIVE" = "1" ]; then
        echo -e "  ${YELLOW}提示：NAT 模式直连不可达, NaiveProxy 将跳过, 其余协议照常部署。${NC}"
    elif [ "$P_NAIVE" = "0" ] && [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ] && [ "$VPS_MODE" = "1" ]; then
        [ "${KEEP_CREDS:-1}" = "1" ] && own_saved=$(nyx_setting_get "REALITY_OWN_DOMAIN")
        [ -n "$own_saved" ] && own_default="Y"
        echo -e "  ${CYAN}Reality 自有域名伪装 (可选): 有自有域名并已解析到本机 (仅 DNS, 不要开 CDN 代理) 时,${NC}"
        echo -e "  ${CYAN}伪装目标可用自己的域名与正式证书, SNI/证书/IP 自洽; 无域名选 N 走借用 SNI, 不影响使用。${NC}"
        echo -e "  ${DIM}启用后 DNS/证书/静态站全自动, 任一步失败自动回退借用 SNI, 不阻断部署。${NC}"
        local own_in=""
        prompt_read "是否启用 Reality 自有域名伪装? [y/N] (默认 ${own_default}${own_saved:+，当前 ${own_saved}}): " own_in
        if [[ "${own_in:-$own_default}" =~ ^[Yy]$ ]]; then
            local own_dom=""
            prompt_read "请输入已解析到本机的域名${own_saved:+ (回车沿用 ${own_saved})} (例如 node.example.com): " own_dom
            own_dom="${own_dom:-$own_saved}"
            if [ -n "$own_dom" ]; then
                REALITY_DOMAIN="$own_dom"
                REALITY_FALLBACK_SNI="www.microsoft.com"
                REALITY_SNI="$own_dom"
            else
                REALITY_DOMAIN="none"
            fi
        else
            REALITY_DOMAIN="none"
        fi
    elif [ "$P_NAIVE" = "1" ] && [ "$VPS_MODE" = "1" ]; then
        if [ -n "$NAIVE_DOMAIN" ]; then
            # 域名已预设不重复问; 两者都选且 Reality 未预设时只问是否共用
            if [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ] && [ -z "$REALITY_DOMAIN" ] \
                && [ "$NAIVE_DOMAIN" != "none" ] && [ "$NAIVE_DOMAIN" != "0" ]; then
                ask_share_reality "$NAIVE_DOMAIN" "NaiveProxy 域名 ${NAIVE_DOMAIN} 是否同时用于 Reality 自有域名伪装? [Y/n] (默认 Y): " 1
            fi
        else
            if [ "${KEEP_CREDS:-1}" = "1" ]; then
                own_saved=$(nyx_setting_get "NAIVE_DOMAIN")
                [ -n "$own_saved" ] || own_saved=$(nyx_setting_get "REALITY_OWN_DOMAIN")
            fi
            [ -n "$own_saved" ] || own_saved="$ACME_DOMAIN"
            echo -e "  ${CYAN}NaiveProxy 必须有自有域名并已解析到本机 (仅 DNS, 不要开 CDN 代理), 正式证书全自动签发;${NC}"
            echo -e "  ${CYAN}无域名或签发失败只跳过 NaiveProxy, 其余协议照常部署。${NC}"
            local own_in=""
            prompt_read "是否提供自有域名启用 NaiveProxy? [Y/n] (默认 Y${own_saved:+，当前 ${own_saved}}): " own_in
            if [[ ! "${own_in:-Y}" =~ ^[Nn]$ ]]; then
                local own_dom=""
                prompt_read "请输入已解析到本机的域名${own_saved:+ (回车沿用 ${own_saved})} (例如 node.example.com): " own_dom
                own_dom="${own_dom:-$own_saved}"
                if [ -n "$own_dom" ]; then
                    NAIVE_DOMAIN="$own_dom"
                    if [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ]; then
                        ask_share_reality "$own_dom" "是否同时用于 Reality 自有域名伪装? [Y/n] (默认 Y): " 1
                    fi
                else
                    NAIVE_DOMAIN="none"
                    [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ] && REALITY_DOMAIN="none"
                fi
            else
                NAIVE_DOMAIN="none"
                [ $((P_REALITY_VISION + P_REALITY_GRPC)) -gt 0 ] && REALITY_DOMAIN="none"
            fi
        fi
    fi

    if [ -n "$REALITY_DOMAIN" ] && [ "$REALITY_DOMAIN" != "none" ]; then
        : # 自有域名模式跳过借用 SNI 优选, REALITY_SNI 已设为自有域名
    elif [ $((P_REALITY_VISION + P_REALITY_GRPC + P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ]; then
        run_sni_selector "www.microsoft.com"
        REALITY_SNI="$SELECTED_SNI"
    else
        REALITY_SNI="www.microsoft.com"
    fi

    # 4. 端口优选、Argo 模式、ECH 开关与网络细节
    echo -e "\n${BRAND}${BOLD}[步骤 4/5]${NC} ${BOLD}抗封锁端口与隧道选项${NC}"
    PREFER_443="0"
    if [ "$VPS_MODE" = "1" ] && [ $((P_REALITY_VISION + P_ANYTLS + P_REALITY_GRPC)) -gt 0 ]; then
        if is_tcp_443_available; then
            local p443_in=""
            prompt_read "检测到标准 TCP 443 端口空闲，是否优先用于主力直连协议(降低高位端口特征)? [Y/n] (默认 Y): " p443_in
            [[ ! "${p443_in:-Y}" =~ ^[Nn]$ ]] && PREFER_443="1"
        else
            echo -e "  ${DIM}提示：本机 TCP 443 端口已被其他服务占用，将自动分配高熵随机端口。${NC}"
        fi
    fi

    ENABLE_ECH="0"
    if [ $P_ARGO -eq 1 ]; then
        echo -e "  ${CYAN}Argo 三路径隧道 (VMess/VLESS/Trojan)：回车用临时隧道，或填入 CF Zero Trust 固定 Token${NC}"
        local tk_in="" dm_in=""
        prompt_read "Cloudflare Argo 固定隧道 Token (留空则用临时隧道): " tk_in
        if [ -n "$tk_in" ]; then
            prompt_read "请输入在 CF 后台绑定的固定隧道域名 (如 argo.example.com): " dm_in
            if [ -n "$dm_in" ]; then
                ARGO_TOKEN="$tk_in"
                ARGO_DOMAIN="$dm_in"
            fi
        fi
        local ech_in=""
        prompt_read "是否为 Clash 现代版订阅中的 Argo 节点开启 ECH (部分弱网 DNS 易超时)? [y/N] (默认 N): " ech_in
        [[ "${ech_in:-N}" =~ ^[Yy]$ ]] && ENABLE_ECH="1" || ENABLE_ECH="0"
    fi

    if [ $P_HY2 -eq 1 ]; then
        local had_creds_w=0
        [ -f "${CONF_DIR}/creds.env" ] && had_creds_w=1
        local obfs_default
        obfs_default=$(resolve_hy2_obfs "$had_creds_w")
        local obfs_in=""
        if [ "$obfs_default" = "1" ]; then
            prompt_read "是否为 Hysteria2 开启 salamander 混淆 (抗 QUIC 特征检测，默认开启)? [Y/n] (默认 Y): " obfs_in
            [[ "${obfs_in:-Y}" =~ ^[Nn]$ ]] && HY2_OBFS="0" || HY2_OBFS="1"
        else
            prompt_read "是否为 Hysteria2 开启 salamander 混淆 (开启后旧客户端配置需重新导入)? [y/N] (默认 N): " obfs_in
            [[ "${obfs_in:-N}" =~ ^[Yy]$ ]] && HY2_OBFS="1" || HY2_OBFS="0"
        fi
    fi

    if [ $P_HY2 -eq 1 ] && [ "$VPS_MODE" = "1" ]; then
        local hop_default="N" hop_saved=""
        if [ -f "${CONF_DIR}/hy2_hop.conf" ] && [ "${KEEP_CREDS:-1}" = "1" ]; then
            hop_default="Y"
            hop_saved=$(cut -d: -f1,2 "${CONF_DIR}/hy2_hop.conf" 2>/dev/null | tr ':' '-')
        fi
        local hop_in=""
        prompt_read "是否为 Hysteria2 开启 UDP 端口跳跃 (需云安全组/防火墙放行对应 UDP 区间)? [y/N] (默认 ${hop_default}): " hop_in
        if [[ "${hop_in:-$hop_default}" =~ ^[Yy]$ ]]; then
            local range_in=""
            prompt_read "跳跃端口范围 (回车=每机随机 auto${hop_saved:+，当前 ${hop_saved}}；或输入 起始-结束): " range_in
            HY2_HOP_RANGE="${range_in:-auto}"
        else
            HY2_HOP_RANGE="none"
        fi
    else
        HY2_HOP_RANGE="${HY2_HOP_RANGE:-none}"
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

    local warp_default warp_in=""
    warp_default=$(resolve_warp_unlock)
    if [ "$warp_default" = "1" ]; then
        prompt_read "是否开启 WARP 路由解锁 (指定流媒体/AI 域名经 Cloudflare WARP 出站, 其余直连)? [Y/n] (默认 Y): " warp_in
        [[ "${warp_in:-Y}" =~ ^[Nn]$ ]] && WARP_UNLOCK="0" || WARP_UNLOCK="1"
    else
        prompt_read "是否开启 WARP 路由解锁 (指定流媒体/AI 域名经 Cloudflare WARP 出站, 其余直连)? [y/N] (默认 N): " warp_in
        [[ "${warp_in:-N}" =~ ^[Yy]$ ]] && WARP_UNLOCK="1" || WARP_UNLOCK="0"
    fi

    # 5. 订阅服务安全策略
    echo -e "\n${BRAND}${BOLD}[步骤 5/5]${NC} ${BOLD}订阅链接托管安全策略${NC}"
    echo -e "  ${GREEN}1.${NC} 临时开放 15 分钟后自动关闭并封堵端口 ${DIM}(推荐，防公网长期暴露；导入后亦可立即 nyx sub-off)${NC}"
    echo -e "  ${YELLOW}2.${NC} 长期常驻运行 ${DIM}(含 32 位随机路径，随时可拉取更新)${NC}"
    local sub_mode=""
    prompt_read "请选择 [1-2] (默认 1): " sub_mode
    [ "${sub_mode:-1}" = "2" ] && SUB_TIMEOUT="0" || SUB_TIMEOUT="900"

    if [ "$VPS_MODE" = "1" ]; then
        local https_default https_in=""
        https_default=$(resolve_sub_https)
        if [ "$https_default" = "1" ]; then
            prompt_read "是否开启 IP 证书加密订阅 (Let's Encrypt 短效证书, 需 80 端口可达, 失败自动降级)? [Y/n] (默认 Y): " https_in
            [[ "${https_in:-Y}" =~ ^[Nn]$ ]] && SUB_HTTPS="0" || SUB_HTTPS="1"
        else
            prompt_read "是否开启 IP 证书加密订阅 (Let's Encrypt 短效证书, 需 80 端口可达, 失败自动降级)? [y/N] (默认 N): " https_in
            [[ "${https_in:-N}" =~ ^[Yy]$ ]] && SUB_HTTPS="1" || SUB_HTTPS="0"
        fi
    else
        echo -e "  ${DIM}提示：NAT 模式 80 端口通常不可达, IP 证书加密订阅已跳过, 请优先 nyx qr 扫码。${NC}"
        SUB_HTTPS="0"
    fi
}

# ------------------------------------------------------------------------------
# 核心部署流程
# ------------------------------------------------------------------------------
deploy_all() {
    local had_existing_creds=0
    [ -f "${CONF_DIR}/creds.env" ] && had_existing_creds=1
    interactive_wizard || return 1

    # 端口互斥与 Naive 唯一协议校验先行: 在停旧服务/改配置之前报错中止,
    # 现有节点不受影响 (校验提前, 零改动中止)
    if ! validate_ports_early || ! validate_naive_only_early; then
        echo -e "\n${RED}部署前校验未通过, 已中止部署 (未改动现有节点配置)。请按上方原因调整后重试。${NC}"
        return 1
    fi

    clear
    print_banner
    echo -e "  ${GREEN}${BOLD}正在按需部署所选协议模块...${NC}\n"

    show_progress 3 "正在清理旧服务与防火墙记录..."
    stop_all_services
    stop_sub_server
    rollback_all_firewall_ports

    install_deps
    optimize_network "$ENABLE_TFO"
    detect_arch
    write_sni_scanner
    write_qr_tool

    mkdir -p "${WORK_DIR}/cert" "${CONF_DIR}" "${WEB_ROOT}"
    echo "$NYX_VERSION" > "${CONF_DIR}/version"
    cd "$WORK_DIR" || exit 1

    # 探测公网 IP
    show_progress 18 "正在探测服务器双栈公网 IP..."
    local server_ip server_ipv6
    server_ip=$(get_server_ip)
    server_ipv6=$(get_server_ipv6)

    ADDR_FAMILY_CODE=$(addr_family_code "$server_ip" "$server_ipv6")
    nyx_setting_set "ADDR_FAMILY" "$(addr_family_label "$server_ip" "$server_ipv6")"
    echo -e "  地址族: $(addr_family_label "$server_ip" "$server_ipv6")${server_ip:+ | IPv4=${server_ip}}${server_ipv6:+ | IPv6=${server_ipv6}}"
    if [ "$ADDR_FAMILY_CODE" = "v6only" ]; then
        echo -e "  ${YELLOW}提示：纯 IPv6 环境下直连节点仅 IPv6 客户端可达；Argo 隧道不受影响；IP 证书加密订阅将跳过 (仅支持 IPv4)，请优先 nyx qr 扫码。${NC}"
    fi
    local ob_norm
    ob_norm=$(normalize_outbound_strategy "$OUTBOUND_STRATEGY" "$server_ip" "$server_ipv6")
    if [ "$ob_norm" != "$OUTBOUND_STRATEGY" ]; then
        echo -e "  ${YELLOW}提示：出站策略 ${OUTBOUND_STRATEGY} 与本机地址族不符，已自动调整为 ${ob_norm}。${NC}"
        OUTBOUND_STRATEGY="$ob_norm"
    fi

    local direct_host="" direct_yaml_host=""
    if [ "$VPS_MODE" = "2" ]; then
        if [ -n "$server_ipv6" ]; then
            direct_host="$(url_host_for_ip "$server_ipv6")"
            direct_yaml_host="$server_ipv6"
        else
            echo -e "\n${YELLOW}提示：NAT 模式下未检测到公网 IPv6，已自动关闭直连协议，仅部署 Argo 三路径隧道。${NC}"
            reset_protocol_flags
            P_ARGO=1
        fi
    else
        if [ -n "$server_ip" ]; then
            direct_host="$server_ip"
            direct_yaml_host="$server_ip"
        elif [ -n "$server_ipv6" ]; then
            direct_host="$(url_host_for_ip "$server_ipv6")"
            direct_yaml_host="$server_ipv6"
        fi
    fi

    local need_singbox=0 need_cert=0
    [ $((P_REALITY_VISION + P_HY2 + P_ARGO + P_TUIC + P_ANYTLS + P_REALITY_GRPC + P_SS + P_NAIVE)) -gt 0 ] && need_singbox=1
    [ $((P_HY2 + P_TUIC + P_ANYTLS)) -gt 0 ] && need_cert=1

    cleanup_unselected_residuals

    # 1. 按需下载核心二进制
    if [ $need_singbox -eq 1 ]; then
        show_progress 25 "正在下载 Sing-box v${PIN_SINGBOX_VER} 核心 (sha256 校验)..."
        local sb_ver="$PIN_SINGBOX_VER"
        if download_verified "https://github.com/SagerNet/sing-box/releases/download/v${sb_ver}/sing-box-${sb_ver}-${ARCH_SB}.tar.gz" \
                "${WORK_DIR}/sb.tar.gz" "$(pinned_sha256 sing-box "$ARCH_SB")"; then
            tar -xzf "${WORK_DIR}/sb.tar.gz" -C "$WORK_DIR" >/dev/null 2>&1
            mv -f "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}/sing-box" "${WORK_DIR}/sing-box" 2>/dev/null || true
            chmod +x "${WORK_DIR}/sing-box" 2>/dev/null || true
        fi
        rm -rf "${WORK_DIR}/sing-box-${sb_ver}-${ARCH_SB}" "${WORK_DIR}/sb.tar.gz"
        [ ! -x "${WORK_DIR}/sing-box" ] && { echo -e "\n${RED}Sing-box 下载或校验失败，已中止部署 (未落盘未校验文件)。${NC}"; exit 1; }
    fi

    if [ $P_ARGO -eq 1 ]; then
        show_progress 34 "正在下载 Cloudflare Argo 组件 cloudflared ${PIN_CLOUDFLARED_VER} (sha256 校验)..."
        download_verified "https://github.com/cloudflare/cloudflared/releases/download/${PIN_CLOUDFLARED_VER}/cloudflared-${ARCH_CF}" \
            "${WORK_DIR}/cloudflared" "$(pinned_sha256 cloudflared "$ARCH_CF")" || true
        chmod +x "${WORK_DIR}/cloudflared" 2>/dev/null || true
        [ ! -x "${WORK_DIR}/cloudflared" ] && { echo -e "\n${RED}cloudflared 下载或校验失败，已中止部署。${NC}"; exit 1; }
    fi

    if [ $P_SNELL -eq 1 ]; then
        show_progress 40 "正在下载官方 Snell v${PIN_SNELL_VER} 服务端 (sha256 校验)..."
        download_verified "https://dl.nssurge.com/snell/snell-server-v${PIN_SNELL_VER}-${ARCH_SNELL}.zip" \
            "${WORK_DIR}/snell.zip" "$(pinned_sha256 snell "$ARCH_SNELL")" || true
        cd "$WORK_DIR" || exit 1
        if [ -s "${WORK_DIR}/snell.zip" ] && unzip -t "${WORK_DIR}/snell.zip" >/dev/null 2>&1; then
            unzip -oq "${WORK_DIR}/snell.zip" -d "${WORK_DIR}/" >/dev/null 2>&1
            chmod +x "${WORK_DIR}/snell-server" 2>/dev/null || true
        fi
        rm -f "${WORK_DIR}/snell.zip"
    fi

    local mita_bin="" mita_systemd=0
    if [ $P_MIERU -eq 1 ]; then
        show_progress 45 "正在下载官方 Mieru (mita) v${PIN_MIERU_VER} 服务端 (sha256 校验)..."
        local mita_ver="$PIN_MIERU_VER"
        local mita_deb_url="https://github.com/enfein/mieru/releases/download/v${mita_ver}/mita_${mita_ver}_${ARCH_MITA}.deb"
        if [ -n "$(pinned_sha256 mieru "$ARCH_MITA")" ]; then
            mkdir -p "${WORK_DIR}/tmp_mita"
            download_verified "$mita_deb_url" "${WORK_DIR}/tmp_mita/mita.deb" \
                "$(pinned_sha256 mieru "$ARCH_MITA")" || true
            if [ -s "${WORK_DIR}/tmp_mita/mita.deb" ]; then
                if command -v dpkg >/dev/null 2>&1 && has_systemd; then
                    dpkg -i "${WORK_DIR}/tmp_mita/mita.deb" >/dev/null 2>&1 || true
                    if command -v mita >/dev/null 2>&1; then
                        mita_bin=$(command -v mita); mita_systemd=1
                        manifest_set "MITA_INSTALLED_BY_NYX" "1"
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
        show_progress 50 "正在下载 Sudoku ${PIN_SUDOKU_TAG} 服务端 (sha256 校验)..."
        local sudoku_url="https://github.com/SUDOKU-ASCII/sudoku/releases/download/${PIN_SUDOKU_TAG}/sudoku-${ARCH_SUDOKU}.tar.gz"
        if [ -n "$(pinned_sha256 sudoku "$ARCH_SUDOKU")" ]; then
            mkdir -p "${WORK_DIR}/tmp_sudoku"
            if download_verified "$sudoku_url" "${WORK_DIR}/tmp_sudoku/s.tar.gz" \
                    "$(pinned_sha256 sudoku "$ARCH_SUDOKU")"; then
                tar -xzf "${WORK_DIR}/tmp_sudoku/s.tar.gz" -C "${WORK_DIR}/tmp_sudoku" >/dev/null 2>&1 || true
            fi
            local sbin
            sbin=$(find "${WORK_DIR}/tmp_sudoku" -type f -name "*sudoku*" ! -name "*.tar.gz" ! -name "*.zip" 2>/dev/null | head -n 1)
            [ -n "$sbin" ] && { mv -f "$sbin" "${WORK_DIR}/sudoku"; chmod +x "${WORK_DIR}/sudoku"; }
            rm -rf "${WORK_DIR}/tmp_sudoku"
        fi
    fi

    # 2. 证书与独立凭证
    # Reality 自有域名伪装先行 (默认关零影响; 失败回退借用 SNI 并修正 REALITY_SNI)
    setup_reality_own_domain "$server_ip" "$server_ipv6" || true
    TLS_IS_OFFICIAL=0
    TLS_SNI="$REALITY_SNI"
    if [ $need_cert -eq 1 ]; then
        issue_tls_certificate "$CERT_MODE" "$ACME_DOMAIN" "$REALITY_SNI"
    fi
    # Naive 最后配置: 才能判断与 Reality/ACME 域名的证书共用关系;
    # need_cert 不含 Naive (不依赖 tls.crt, 单独部署不生成自签证书)
    setup_naive_domain "$server_ip" "$server_ipv6" || true

    show_progress 58 "正在加载或生成独立协议密钥、随机填充策略与离散端口..."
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

    local uuid_argo_vl uuid_argo_vm uuid_argo_tr uuid_rel_v uuid_rel_g uuid_tuic
    uuid_argo_vl=$(load_or_gen_cred "UUID_ARGO_VL" "cat /proc/sys/kernel/random/uuid")
    uuid_argo_vm=$(load_or_gen_cred "UUID_ARGO_VM" "cat /proc/sys/kernel/random/uuid")
    uuid_argo_tr=$(load_or_gen_cred "UUID_ARGO_TR" "openssl rand -hex 16")
    uuid_rel_v=$(load_or_gen_cred "UUID_REL_V" "cat /proc/sys/kernel/random/uuid")
    uuid_rel_g=$(load_or_gen_cred "UUID_REL_G" "cat /proc/sys/kernel/random/uuid")
    uuid_tuic=$(load_or_gen_cred "UUID_TUIC" "cat /proc/sys/kernel/random/uuid")

    local pass_hy2 pass_tuic pass_anytls pass_ss pass_snell pass_mieru pass_sudoku
    pass_hy2=$(load_or_gen_cred "PASS_HY2" "openssl rand -hex 14")
    local hy2_obfs_active=0 pass_hy2_obfs=""
    if [ $P_HY2 -eq 1 ]; then
        hy2_obfs_active=$(resolve_hy2_obfs "$had_existing_creds")
        nyx_setting_set "HY2_OBFS_ENABLED" "$hy2_obfs_active"
        if [ "$hy2_obfs_active" = "1" ]; then
            pass_hy2_obfs=$(load_or_gen_cred "PASS_HY2_OBFS" "openssl rand -hex 14")
        fi
    fi
    pass_tuic=$(load_or_gen_cred "PASS_TUIC" "openssl rand -hex 14")
    pass_anytls=$(load_or_gen_cred "PASS_ANYTLS" "openssl rand -hex 14")
    pass_ss=$(load_or_gen_cred "PASS_SS" "openssl rand -hex 14")
    pass_snell=$(load_or_gen_cred "PASS_SNELL" "openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 24")
    pass_mieru=$(load_or_gen_cred "PASS_MIERU" "openssl rand -hex 14")
    pass_sudoku=$(load_or_gen_cred "PASS_SUDOKU" "openssl rand -hex 14")
    # Naive 凭证仅生效时生成, 默认关部署 creds.env 零新增行
    local naive_user="" pass_naive=""
    if [ "${NAIVE_ACTIVE:-0}" = "1" ]; then
        naive_user=$(load_or_gen_cred "NAIVE_USER" "echo nv_\$(openssl rand -hex 4)")
        pass_naive=$(load_or_gen_cred "PASS_NAIVE" "openssl rand -hex 14")
    fi

    local urlpath_vl urlpath_vm urlpath_tr grpc_service mieru_user ss_method anytls_padding_json
    urlpath_vl=$(load_or_gen_cred "PATH_VL" "echo vl-\$(openssl rand -hex 5)")
    urlpath_vm=$(load_or_gen_cred "PATH_VM" "echo vm-\$(openssl rand -hex 5)")
    urlpath_tr=$(load_or_gen_cred "PATH_TR" "echo tr-\$(openssl rand -hex 5)")
    grpc_service=$(load_or_gen_cred "GRPC_SVC" "echo gr-\$(openssl rand -hex 5)")
    mieru_user=$(load_or_gen_cred "MIERU_USER" "echo mu_\$(openssl rand -hex 4)")
    anytls_padding_json=$(load_or_gen_cred "ANYTLS_PADDING_JSON" "gen_random_anytls_padding")
    ss_method="aes-128-gcm"

    # 离散分配端口（支持标准 443 优先分配给主力直连 TCP 协议）
    USED_PORTS_IN_RUN=""
    [ "$REALITY_OWN_ACTIVE" = "1" ] && [ -n "$REALITY_OWN_SITE_PORT" ] \
        && USED_PORTS_IN_RUN=" ${REALITY_OWN_SITE_PORT}"
    local p_argo_entry=0 p_argo_vl=0 p_argo_vm=0 p_argo_tr=0
    local p_rel_v=0 p_rel_g=0 p_hy2=0 p_tuic=0 p_anytls=0 p_ss=0 p_snell=0 p_mieru=0 p_sudoku=0 p_naive=0
    local assigned_443=0

    if [ $P_ARGO -eq 1 ]; then
        p_argo_entry=$(alloc_port "ARGO_ENTRY" 11000 14900)
        p_argo_vl=$(alloc_port "ARGO_VL" 11000 14900)
        p_argo_vm=$(alloc_port "ARGO_VM" 11000 14900)
        p_argo_tr=$(alloc_port "ARGO_TR" 11000 14900)
    fi

    # Naive 端口在 Argo 之后、Vision 之前分配并登记, 后续随机分配全避让;
    # 不进 PREFER_443 链, 443 归属与此前完全一致
    if [ "${NAIVE_ACTIVE:-0}" = "1" ]; then
        if ! p_naive=$(resolve_naive_port); then
            echo -e "\n${RED}NaiveProxy 端口指定有误, 已中止部署。请按上方原因调整 NAIVE_PORT 后重试。${NC}"
            exit 1
        fi
        USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} ${p_naive}"
        open_firewall_port "$p_naive" "tcp"
        echo -e "  ${DIM}提示：NaiveProxy 端口 TCP ${p_naive} 已在本机防火墙放行; 云安全组如有拦截, 请手动放行该端口。${NC}"
    fi

    if [ $P_REALITY_VISION -eq 1 ]; then
        if [ "${PREFER_443:-0}" = "1" ] && [ $assigned_443 -eq 0 ] && ! is_port_in_use 443; then
            p_rel_v=443; assigned_443=1; USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} 443"; save_port_env "REALITY_VISION" 443
        else
            p_rel_v=$(alloc_port "REALITY_VISION" 15000 58000)
        fi
        open_firewall_port "$p_rel_v" "tcp"
    fi
    if [ $P_ANYTLS -eq 1 ]; then
        if [ "${PREFER_443:-0}" = "1" ] && [ $assigned_443 -eq 0 ] && ! is_port_in_use 443; then
            p_anytls=443; assigned_443=1; USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} 443"; save_port_env "ANYTLS" 443
        else
            p_anytls=$(alloc_port "ANYTLS" 15000 58000)
        fi
        open_firewall_port "$p_anytls" "tcp"
    fi
    if [ $P_REALITY_GRPC -eq 1 ]; then
        if [ "${PREFER_443:-0}" = "1" ] && [ $assigned_443 -eq 0 ] && ! is_port_in_use 443; then
            p_rel_g=443; assigned_443=1; USED_PORTS_IN_RUN="${USED_PORTS_IN_RUN} 443"; save_port_env "REALITY_GRPC" 443
        else
            p_rel_g=$(alloc_port "REALITY_GRPC" 15000 58000)
        fi
        open_firewall_port "$p_rel_g" "tcp"
    fi
    if [ $P_HY2 -eq 1 ]; then p_hy2=$(alloc_port "HYSTERIA2" 15000 58000); open_firewall_port "$p_hy2" "udp"; fi
    if [ $P_TUIC -eq 1 ]; then p_tuic=$(alloc_port "TUIC" 15000 58000); open_firewall_port "$p_tuic" "udp"; fi
    if [ $P_SS -eq 1 ]; then p_ss=$(alloc_port "SHADOWSOCKS" 15000 58000); open_firewall_port "$p_ss" "both"; fi
    if [ $P_SNELL -eq 1 ]; then p_snell=$(alloc_port "SNELL" 15000 58000); open_firewall_port "$p_snell" "both"; fi
    if [ $P_MIERU -eq 1 ]; then p_mieru=$(alloc_port "MIERU" 15000 58000); open_firewall_port "$p_mieru" "tcp"; fi
    if [ $P_SUDOKU -eq 1 ]; then p_sudoku=$(alloc_port "SUDOKU" 15000 58000); open_firewall_port "$p_sudoku" "tcp"; fi

    local hy2_hop_active=0 hy2_hop_start="" hy2_hop_end=""
    if [ $P_HY2 -eq 1 ] && [ "$VPS_MODE" = "1" ]; then
        if [ -z "$HY2_HOP_RANGE" ] && [ -f "${CONF_DIR}/hy2_hop.conf" ] && [ "${KEEP_CREDS:-1}" = "1" ]; then
            HY2_HOP_RANGE=$(cut -d: -f1,2 "${CONF_DIR}/hy2_hop.conf" 2>/dev/null | tr ':' '-')
        fi
        if [ "$HY2_HOP_RANGE" = "auto" ]; then
            if [ -f "${CONF_DIR}/hy2_hop.conf" ] && [ "${KEEP_CREDS:-1}" = "1" ]; then
                HY2_HOP_RANGE=$(cut -d: -f1,2 "${CONF_DIR}/hy2_hop.conf" 2>/dev/null | tr ':' '-')
            else
                HY2_HOP_RANGE=$(gen_random_hop_range "$USED_PORTS_IN_RUN")
            fi
        fi
        if [[ "$HY2_HOP_RANGE" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            hy2_hop_start="${BASH_REMATCH[1]}"
            hy2_hop_end="${BASH_REMATCH[2]}"
            if validate_hop_range "$hy2_hop_start" "$hy2_hop_end"; then
                setup_hy2_port_hopping "$hy2_hop_start" "$hy2_hop_end" "$p_hy2"
                hy2_hop_active=1
            else
                echo -e "  ${YELLOW}提示：跳跃区间 ${HY2_HOP_RANGE} 不合法 (需 1024<=起始<结束<=65535 且宽度<=1000)，已降级为单端口。${NC}"
                hy2_hop_start="" hy2_hop_end=""
            fi
        fi
    fi

    USED_PORTS_IN_RUN=" ${p_argo_entry} ${p_argo_vl} ${p_argo_vm} ${p_argo_tr} ${p_naive} ${p_rel_v} ${p_rel_g} ${p_hy2} ${p_tuic} ${p_anytls} ${p_ss} ${p_snell} ${p_mieru} ${p_sudoku} ${REALITY_OWN_SITE_PORT:-}"
    local sub_port
    if ! sub_port=$(resolve_sub_port); then
        echo -e "\n${RED}订阅端口指定有误, 已中止部署 (未改动现有节点配置)。请按上方原因调整 SUB_PORT 后重试。${NC}"
        exit 1
    fi

    # WARP 路由解锁: 默认关; 注册失败降级直连, 不中止部署
    # save-ip 出口救援启用时强制 WARP 全局出站 (route.final=warp-out)
    local warp_active=0 warp_global=0 save_ip_on=0
    [ "$(resolve_save_ip)" = "1" ] && save_ip_on=1
    WARP_PRIVATE_KEY="" WARP_PEER_PUB="" WARP_ENDPOINT_HOST="" WARP_ENDPOINT_PORT=""
    WARP_ADDR_V4="" WARP_ADDR_V6="" WARP_RESERVED=""
    if [ "$(resolve_warp_unlock)" = "1" ] || [ $save_ip_on -eq 1 ]; then
        if [ $need_singbox -eq 0 ]; then
            echo -e "  ${YELLOW}提示：未选择 sing-box 协议, WARP 无出站可挂, 已跳过。${NC}"
            [ $save_ip_on -eq 1 ] && nyx_setting_set "SAVE_IP_ENABLED" "0"
        elif ensure_warp_account; then
            warp_active=1
            [ "$(resolve_warp_unlock)" = "1" ] && nyx_setting_set "WARP_UNLOCK_ENABLED" "1" \
                || nyx_setting_set "WARP_UNLOCK_ENABLED" "0"
            if [ $save_ip_on -eq 1 ]; then
                warp_global=1
                nyx_setting_set "SAVE_IP_ENABLED" "1"
                echo -e "  ${CYAN}save-ip 出口救援已启用: WARP 全局出站 (nyx save-ip --off 恢复)。${NC}"
            fi
        else
            echo -e "  ${YELLOW}警告：WARP 账户注册失败, 已降级为全部直连 (节点不受影响, 可稍后重跑部署重试)。${NC}"
            nyx_setting_set "WARP_UNLOCK_ENABLED" "0"
            [ $save_ip_on -eq 1 ] && nyx_setting_set "SAVE_IP_ENABLED" "0"
        fi
    else
        nyx_setting_set "WARP_UNLOCK_ENABLED" "0"
        nyx_setting_set "SAVE_IP_ENABLED" "0"
    fi
    # WARP 分流清单: 基础 (内置或 WARP_UNLOCK_DOMAINS 整表覆盖) + 追加 - 直连例外(路由优先)
    local warp_base_domains warp_extra_domains warp_direct_domains warp_domains item
    warp_base_domains=$(normalize_domain_list "${WARP_UNLOCK_DOMAINS:-$WARP_DEFAULT_DOMAINS}" "WARP 基础清单")
    [ -n "$warp_base_domains" ] || warp_base_domains="$WARP_DEFAULT_DOMAINS"
    warp_extra_domains=$(resolve_warp_custom_list "$WARP_EXTRA_DOMAINS" "WARP_EXTRA_DOMAINS" "WARP 追加清单")
    warp_direct_domains=$(resolve_warp_custom_list "$WARP_DIRECT_DOMAINS" "WARP_DIRECT_DOMAINS" "WARP 直连例外")
    nyx_setting_set "WARP_BASE_DOMAINS" "$warp_base_domains"
    nyx_setting_set "WARP_EXTRA_DOMAINS" "$warp_extra_domains"
    nyx_setting_set "WARP_DIRECT_DOMAINS" "$warp_direct_domains"
    warp_domains="$warp_base_domains"
    local old_ifs_w="$IFS"; IFS=','
    for item in $warp_extra_domains; do
        [ -n "$item" ] || continue
        domain_list_contains "$warp_domains" "$item" || warp_domains="${warp_domains},${item}"
    done
    IFS="$old_ifs_w"

    # 3. 安全生成并校验 Sing-box 1.12+ 配置
    if [ $need_singbox -eq 1 ]; then
        show_progress 64 "正在生成并校验 Sing-box 按需配置..."
        export P_ARGO P_REALITY_VISION P_REALITY_GRPC P_ANYTLS P_HY2 P_TUIC P_SS NAIVE_ACTIVE ENABLE_TFO
        export p_argo_vl p_argo_vm p_argo_tr p_rel_v p_rel_g p_anytls p_hy2 p_tuic p_ss p_naive
        export uuid_argo_vl uuid_argo_vm uuid_argo_tr uuid_rel_v uuid_rel_g uuid_tuic
        export urlpath_vl urlpath_vm urlpath_tr grpc_service REALITY_SNI TLS_SNI reality_priv reality_sid
        export REALITY_DEST_HOST REALITY_DEST_PORT
        export pass_anytls pass_hy2 pass_tuic pass_ss ss_method anytls_padding_json WORK_DIR OUTBOUND_STRATEGY
        export naive_user pass_naive NAIVE_RESOLVED_DOMAIN NAIVE_CERT_PATH NAIVE_KEY_PATH
        export hy2_obfs_active pass_hy2_obfs
        export warp_active warp_global warp_domains warp_direct_domains WARP_PRIVATE_KEY WARP_PEER_PUB WARP_ENDPOINT_HOST
        export WARP_ENDPOINT_PORT WARP_ADDR_V4 WARP_ADDR_V6 WARP_RESERVED

        python3 - <<'PYEOF'
import json, os

def flag(name):
    return os.environ.get(name, "0") == "1"

tfo = flag("ENABLE_TFO")
work_dir = os.environ["WORK_DIR"]
reality_sni = os.environ["REALITY_SNI"]
tls_sni = os.environ["TLS_SNI"]
reality_dest = os.environ.get("REALITY_DEST_HOST") or reality_sni
reality_dest_port = int(os.environ.get("REALITY_DEST_PORT") or 443)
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
        "type": "vmess",
        "tag": "argo-vmess-in",
        "listen": "127.0.0.1",
        "listen_port": int(os.environ["p_argo_vm"]),
        "users": [{"uuid": os.environ["uuid_argo_vm"], "alterId": 0}],
        "transport": {
            "type": "ws",
            "path": "/" + os.environ["urlpath_vm"],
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
                "handshake": {"server": reality_dest, "server_port": reality_dest_port},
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
                "handshake": {"server": reality_dest, "server_port": reality_dest_port},
                "private_key": os.environ["reality_priv"],
                "short_id": [os.environ["reality_sid"]]
            }
        }
    })

if flag("P_ANYTLS"):
    try:
        pad_scheme = json.loads(os.environ.get("anytls_padding_json", "[]"))
        if not isinstance(pad_scheme, list) or len(pad_scheme) < 5:
            raise ValueError("fallback")
    except Exception:
        pad_scheme = [
            "stop=8", "0=28-42", "1=110-380",
            "2=360-520,c,480-960,c,480-960,c,480-960",
            "3=10-20,480-980", "4=480-980", "5=480-980", "6=480-980", "7=480-980"
        ]
    inbounds.append({
        "type": "anytls",
        "tag": "anytls-in",
        "listen": "::",
        "listen_port": int(os.environ["p_anytls"]),
        "tcp_fast_open": tfo,
        "users": [{"password": os.environ["pass_anytls"]}],
        "padding_scheme": pad_scheme,
        "tls": {
            "enabled": True,
            "server_name": tls_sni,
            "certificate_path": f"{work_dir}/cert/tls.crt",
            "key_path": f"{work_dir}/cert/tls.key"
        }
    })

if flag("P_HY2"):
    hy2_inbound = {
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
    }
    if flag("hy2_obfs_active") and os.environ.get("pass_hy2_obfs"):
        hy2_inbound["obfs"] = {"type": "salamander", "password": os.environ["pass_hy2_obfs"]}
    inbounds.append(hy2_inbound)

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

if flag("NAIVE_ACTIVE"):
    # TCP-only: HTTP/2 over TLS, 不开 QUIC; 正式证书由部署期保证,
    # sing-box check 对无 TLS 配置也放行, 不能靠校验兜底
    inbounds.append({
        "type": "naive",
        "tag": "naive-in",
        "listen": "::",
        "listen_port": int(os.environ["p_naive"]),
        "network": "tcp",
        "users": [{
            "username": os.environ["naive_user"],
            "password": os.environ["pass_naive"]
        }],
        "tls": {
            "enabled": True,
            "server_name": os.environ["NAIVE_RESOLVED_DOMAIN"],
            "certificate_path": os.environ["NAIVE_CERT_PATH"],
            "key_path": os.environ["NAIVE_KEY_PATH"]
        }
    })

endpoints = []
route_rules = []
if flag("warp_active") and os.environ.get("WARP_PRIVATE_KEY"):
    warp_addrs = [os.environ["WARP_ADDR_V4"] + "/32"]
    if os.environ.get("WARP_ADDR_V6"):
        warp_addrs.append(os.environ["WARP_ADDR_V6"].split("/")[0] + "/128")
    peer = {
        "address": (os.environ.get("WARP_ENDPOINT_HOST") or "engage.cloudflareclient.com").rsplit(":", 1)[0]
                   if (os.environ.get("WARP_ENDPOINT_HOST") or "").count(":") == 1
                   else (os.environ.get("WARP_ENDPOINT_HOST") or "engage.cloudflareclient.com"),
        "port": int(os.environ.get("WARP_ENDPOINT_PORT") or 2408),
        "public_key": os.environ["WARP_PEER_PUB"],
        "allowed_ips": ["0.0.0.0/0", "::/0"],
        "persistent_keepalive_interval": 25,
    }
    reserved = [int(x) for x in os.environ.get("WARP_RESERVED", "").split(",") if x.strip().isdigit()]
    if reserved:
        peer["reserved"] = reserved
    endpoints.append({
        "type": "wireguard",
        "tag": "warp-out",
        "mtu": 1280,
        "domain_resolver": {"server": "local", "strategy": "prefer_ipv4"},
        "address": warp_addrs,
        "private_key": os.environ["WARP_PRIVATE_KEY"],
        "peers": [peer],
    })
    direct_domains = [d.strip() for d in os.environ.get("warp_direct_domains", "").split(",") if d.strip()]
    if direct_domains:
        route_rules.append({
            "domain_suffix": direct_domains,
            "outbound": "direct",
        })
    domains = [d.strip() for d in os.environ.get("warp_domains", "").split(",") if d.strip()]
    if domains:
        route_rules.append({
            "domain_suffix": domains,
            "outbound": "warp-out",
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
        "default_domain_resolver": {"server": "local", "strategy": ob_strat}
    }
}
if endpoints:
    cfg["endpoints"] = endpoints
    if flag("warp_global"):
        route_rules = [{"port": 53, "action": "hijack-dns"}] + route_rules
    cfg["route"]["rules"] = route_rules
    cfg["route"]["final"] = "warp-out" if flag("warp_global") else "direct"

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

    # 4. 按需启动独立进程 (Snell / Mieru / Sudoku / Argo 三路径)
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
            # mita unit 由系统包提供, 用 drop-in 补自动拉起, 不改包内文件
            mkdir -p /etc/systemd/system/mita.service.d
            printf '[Service]\nRestart=on-failure\nRestartSec=3\n' > /etc/systemd/system/mita.service.d/nyx-restart.conf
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
        show_progress 80 "正在启动单 Argo 三路径分流器 (VMess/VLESS/Trojan) 与隧道..."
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
        if b"/${urlpath_vm}" in first_line:
            target_port = ${p_argo_vm}
        elif b"/${urlpath_tr}" in first_line:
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
        create_systemd_service "nyx-argo-router" "Nyx Argo Three-Path WS Router" "/usr/bin/python3 ${WORK_DIR}/argo_router.py" "nyx-singbox.service"

        local ips
        ips=$(argo_edge_ip_version "$server_ip" "$server_ipv6")

        if [ -n "$ARGO_TOKEN" ] && [ -n "$ARGO_DOMAIN" ]; then
            argo_domain="$ARGO_DOMAIN"
            argo_mode_desc="固定隧道 (${argo_domain} | 回源端口: http://127.0.0.1:${p_argo_entry})"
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

    # 5. 生成完整客户端配置 (nodes.txt + 现代版 clash.yaml + 兼容版 clash-legacy.yaml + surge.conf)
    show_progress 92 "正在生成节点链接与双版本 Clash 订阅 (现代版 + 老客户端兼容版)..."
    local ips_meta
    ips_meta=$(argo_edge_ip_version "$server_ip" "$server_ipv6")
    local isp node_tag
    isp=$(curl -${ips_meta} -s --connect-timeout 3 https://speed.cloudflare.com/meta 2>/dev/null | awk -F\" '{print $26"-"$18}' | sed -e 's/ /_/g' || true)
    node_tag=$(echo "$isp" | sed -e 's/_/%20/g' -e 's/,/%2C/g')
    [[ -z "$node_tag" || "$node_tag" == "-" ]] && node_tag="Nyx"

    export WORK_DIR VPS_MODE ENABLE_TFO ENABLE_ECH TLS_IS_OFFICIAL TLS_SNI REALITY_SNI
    export direct_host direct_yaml_host server_ip server_ipv6 node_tag argo_domain
    export P_REALITY_VISION P_HY2 P_TUIC P_ANYTLS P_REALITY_GRPC P_MIERU P_SUDOKU P_SS P_SNELL P_ARGO NAIVE_ACTIVE
    export p_rel_v p_hy2 p_tuic p_anytls p_rel_g p_mieru p_sudoku p_ss p_snell p_naive
    export uuid_rel_v uuid_rel_g uuid_tuic uuid_argo_vl uuid_argo_vm uuid_argo_tr
    export reality_pub reality_sid pass_hy2 pass_tuic pass_anytls pass_mieru pass_sudoku pass_ss pass_snell
    export naive_user pass_naive NAIVE_RESOLVED_DOMAIN
    export mieru_user ss_method grpc_service urlpath_vl urlpath_vm urlpath_tr
    export hy2_hop_active hy2_hop_start hy2_hop_end snell_ok mieru_ok sudoku_ok
    export hy2_obfs_active pass_hy2_obfs

    local legacy_generated="0"
    legacy_generated=$(python3 - <<'PYEOF'
import base64, json, os
from urllib.parse import quote as url_quote

e = os.environ
def flag(k): return e.get(k, "0") == "1"

work_dir = e["WORK_DIR"]
node_tag = e["node_tag"]
tfo_bool = "true" if flag("ENABLE_TFO") else "false"
tfo_q = "&tfo=1" if flag("ENABLE_TFO") else ""
enable_ech = flag("ENABLE_ECH")

direct_host = e.get("direct_host", "")
direct_yaml_host = e.get("direct_yaml_host", "")
server_ip = e.get("server_ip", "")
server_ipv6 = e.get("server_ipv6", "")
argo_domain = e.get("argo_domain", "")
reality_sni = e["REALITY_SNI"]
tls_sni = e["TLS_SNI"]

if flag("TLS_IS_OFFICIAL"):
    tls_skip_yaml = "false"
    tls_insec_q = ""
    tls_allow_insec_q = ""
    tls_connect_host = tls_sni
    tls_connect_yaml = tls_sni
else:
    tls_skip_yaml = "true"
    tls_insec_q = "&insecure=1"
    tls_allow_insec_q = "&allow_insecure=1"
    tls_connect_host = direct_host
    tls_connect_yaml = direct_yaml_host

nodes = []
surge_lines = []
extra_lines = []
modern_blocks = []
modern_names = []
legacy_blocks = []
legacy_names = []
naive_blocks = []
naive_names = []

def add_proxy(name, block_modern, is_legacy=True, block_legacy=None):
    modern_names.append(name)
    modern_blocks.append(block_modern)
    if is_legacy:
        legacy_names.append(name)
        legacy_blocks.append(block_legacy if block_legacy is not None else block_modern)

# Clash 代理块构建: 现代版/legacy 共用, 字段差异由调用方以参数传入
def proxy_block(name, typ, server, port, *fields, quote_server=True, pre_server=(), port_suffix=""):
    srv = f'"{server}"' if quote_server else server
    lines = [f'  - name: "{name}"', f"    type: {typ}"]
    lines += [f"    {x}" for x in pre_server]
    lines += [f"    server: {srv}", f"    port: {port}{port_suffix}"]
    lines += [f"    {x}" for x in fields]
    return "\n".join(lines)

def ws_fields(path):
    return ("network: ws", "ws-opts:", f"  path: /{path}", "  max-early-data: 2048",
            "  early-data-header-name: Sec-WebSocket-Protocol", "  headers:",
            f"    Host: {argo_domain}")

if direct_host:
    if flag("P_REALITY_VISION"):
        pn = f"{node_tag}-Reality-Vision"
        nodes.append(
            f"vless://{e['uuid_rel_v']}@{direct_host}:{e['p_rel_v']}"
            f"?encryption=none&flow=xtls-rprx-vision&security=reality&sni={reality_sni}"
            f"&fp=chrome&pbk={e['reality_pub']}&sid={e['reality_sid']}&type=tcp{tfo_q}#{pn}"
        )
        blk = proxy_block(pn, "vless", direct_yaml_host, e['p_rel_v'],
            f"uuid: {e['uuid_rel_v']}", "network: tcp", "tls: true", "udp: true", f"tfo: {tfo_bool}",
            "flow: xtls-rprx-vision", f"servername: {reality_sni}", "reality-opts:",
            f"  public-key: {e['reality_pub']}", f"  short-id: \"{e['reality_sid']}\"",
            "client-fingerprint: chrome")
        add_proxy(pn, blk, is_legacy=True)

    if flag("P_ANYTLS"):
        pn = f"{node_tag}-AnyTLS"
        nodes.append(
            f"anytls://{e['pass_anytls']}@{tls_connect_host}:{e['p_anytls']}"
            f"?sni={tls_sni}{tls_insec_q}{tfo_q}#{pn}"
        )
        # 严格保持最简稳态字段，不写入 min-idle-session，规避安卓端断流坑
        blk = proxy_block(pn, "anytls", tls_connect_yaml, e['p_anytls'],
            f"password: \"{e['pass_anytls']}\"", "client-fingerprint: chrome", "udp: true", f"tfo: {tfo_bool}",
            f"sni: {tls_sni}", f"skip-cert-verify: {tls_skip_yaml}")
        add_proxy(pn, blk, is_legacy=False)

    if flag("P_HY2"):
        pn = f"{node_tag}-Hysteria2"
        mport_q = ""
        mport_line = ""
        if flag("hy2_hop_active"):
            mport_q = f"&mport={e['hy2_hop_start']}-{e['hy2_hop_end']}"
            mport_line = f"\n    ports: {e['hy2_hop_start']}-{e['hy2_hop_end']}"
        obfs_q = ""
        obfs_line = ""
        if flag("hy2_obfs_active") and e.get("pass_hy2_obfs"):
            obfs_q = f"&obfs=salamander&obfs-password={e['pass_hy2_obfs']}"
            obfs_line = f"\n    obfs: salamander\n    obfs-password: \"{e['pass_hy2_obfs']}\""
        nodes.append(
            f"hysteria2://{e['pass_hy2']}@{tls_connect_host}:{e['p_hy2']}"
            f"?sni={tls_sni}{tls_insec_q}{obfs_q}{mport_q}#{pn}"
        )
        blk = proxy_block(pn, "hysteria2", tls_connect_yaml, e['p_hy2'],
            f"password: \"{e['pass_hy2']}\"{obfs_line}", f"sni: {tls_sni}", f"skip-cert-verify: {tls_skip_yaml}",
            "alpn:", "  - h3", port_suffix=mport_line)
        add_proxy(pn, blk, is_legacy=True)

    if flag("P_TUIC"):
        pn = f"{node_tag}-TUICv5"
        nodes.append(
            f"tuic://{e['uuid_tuic']}:{e['pass_tuic']}@{tls_connect_host}:{e['p_tuic']}"
            f"?congestion_control=bbr&alpn=h3&sni={tls_sni}&udp_relay_mode=native&reduce_rtt=1{tls_allow_insec_q}#{pn}"
        )
        blk = proxy_block(pn, "tuic", tls_connect_yaml, e['p_tuic'],
            f"uuid: {e['uuid_tuic']}", f"password: \"{e['pass_tuic']}\"", "alpn:", "  - h3", "reduce-rtt: true",
            "udp-relay-mode: native", "congestion-controller: bbr", f"sni: {tls_sni}",
            f"skip-cert-verify: {tls_skip_yaml}")
        add_proxy(pn, blk, is_legacy=True)

    if flag("P_REALITY_GRPC"):
        pn = f"{node_tag}-Reality-gRPC"
        nodes.append(
            f"vless://{e['uuid_rel_g']}@{direct_host}:{e['p_rel_g']}"
            f"?encryption=none&security=reality&sni={reality_sni}&fp=chrome"
            f"&pbk={e['reality_pub']}&sid={e['reality_sid']}&type=grpc"
            f"&serviceName={e['grpc_service']}&mode=gun{tfo_q}#{pn}"
        )
        blk = proxy_block(pn, "vless", direct_yaml_host, e['p_rel_g'],
            f"uuid: {e['uuid_rel_g']}", "network: grpc", "tls: true", "udp: true", f"tfo: {tfo_bool}",
            f"servername: {reality_sni}", "grpc-opts:", f"  grpc-service-name: {e['grpc_service']}",
            "reality-opts:", f"  public-key: {e['reality_pub']}", f"  short-id: \"{e['reality_sid']}\"",
            "client-fingerprint: chrome")
        add_proxy(pn, blk, is_legacy=True)

    if flag("P_MIERU") and flag("mieru_ok"):
        pn = f"{node_tag}-Mieru"
        blk = proxy_block(pn, "mieru", direct_yaml_host, e['p_mieru'],
            "transport: TCP", f"username: \"{e['mieru_user']}\"", f"password: \"{e['pass_mieru']}\"",
            "multiplexing: MULTIPLEXING_LOW", "handshake-mode: HANDSHAKE_STANDARD")
        add_proxy(pn, blk, is_legacy=False)
        extra_lines.append(f"[Mieru]  server={direct_yaml_host} | port={e['p_mieru']} | user={e['mieru_user']} | pass={e['pass_mieru']}")

    if flag("P_SUDOKU") and flag("sudoku_ok"):
        pn = f"{node_tag}-Sudoku"
        blk = proxy_block(pn, "sudoku", direct_yaml_host, e['p_sudoku'],
            f"key: \"{e['pass_sudoku']}\"", "aead-method: aes-128-gcm", "padding-min: 10", "padding-max: 30")
        add_proxy(pn, blk, is_legacy=False)
        extra_lines.append(f"[Sudoku] server={direct_yaml_host} | port={e['p_sudoku']} | key={e['pass_sudoku']} | aead=aes-128-gcm")

    if flag("P_SS"):
        pn = f"{node_tag}-Shadowsocks"
        ss_b64 = base64.b64encode(f"{e['ss_method']}:{e['pass_ss']}".encode()).decode()
        ss_tfo = "?tfo=1" if flag("ENABLE_TFO") else ""
        nodes.append(f"ss://{ss_b64}@{direct_host}:{e['p_ss']}{ss_tfo}#{pn}")
        blk = proxy_block(pn, "ss", direct_yaml_host, e['p_ss'],
            f"cipher: {e['ss_method']}", f"password: \"{e['pass_ss']}\"", "udp: true", f"tfo: {tfo_bool}")
        add_proxy(pn, blk, is_legacy=True)

if flag("NAIVE_ACTIVE"):
    # server 必须为域名 (证书校验与 SNI 靠它); 只进独立订阅 clash-naive.yaml,
    # 不进主订阅 clash.yaml: 旧内核遇未知 type 整份订阅校验失败 (实机证实),
    # 启用 Naive 不得破坏现有客户端订阅
    pn = f"{node_tag}-Naive"
    naive_dom = e["NAIVE_RESOLVED_DOMAIN"]
    nodes.append(
        f"naive+https://{url_quote(e['naive_user'], safe='')}:{url_quote(e['pass_naive'], safe='')}"
        f"@{naive_dom}:{e['p_naive']}/?padding=true#{pn}"
    )
    # Shadowrocket 原生类型为 HTTP2, 链接 http2://base64(user:pass@host:port);
    # naive+https 在其界面显示为 HTTPS 且 padding/uot 参数不生效, 故双链接并行
    sr_b64 = base64.b64encode(
        f"{e['naive_user']}:{e['pass_naive']}@{naive_dom}:{e['p_naive']}".encode()).decode()
    nodes.append(f"http2://{sr_b64}?padding=1&uot=2&peer={naive_dom}#{pn}")
    blk = proxy_block(pn, "naive", naive_dom, e['p_naive'],
        f"username: \"{e['naive_user']}\"", f"password: \"{e['pass_naive']}\"",
        "protocol: https", "udp: true", "udp-over-tcp: true", "udp-over-tcp-version: 2",
        f"sni: {naive_dom}", "skip-cert-verify: false")
    naive_names.append(pn)
    naive_blocks.append(blk)

if flag("P_SNELL") and flag("snell_ok"):
    if e.get("VPS_MODE") != "2" and server_ip:
        pn = f"{node_tag}-Snell-v4"
        blk = proxy_block(pn, "snell", server_ip, e['p_snell'],
            f"psk: \"{e['pass_snell']}\"", "version: 4", "udp: true", f"tfo: {tfo_bool}", quote_server=False)
        add_proxy(pn, blk, is_legacy=True)
        sline = f"{pn} = snell, {server_ip}, {e['p_snell']}, psk={e['pass_snell']}, version=4, reuse=true, tfo={tfo_bool}"
        surge_lines.append(sline)
        extra_lines.append(f"[Snell]  {sline}")
    if server_ipv6:
        pn = f"{node_tag}-Snell-v6"
        blk = proxy_block(pn, "snell", server_ipv6, e['p_snell'],
            f"psk: \"{e['pass_snell']}\"", "version: 4", "udp: true", f"tfo: {tfo_bool}", pre_server=("ip-version: ipv6",))
        add_proxy(pn, blk, is_legacy=True)
        sline6 = f"{pn} = snell, {server_ipv6}, {e['p_snell']}, psk={e['pass_snell']}, version=4, reuse=true, tfo={tfo_bool}"
        surge_lines.append(sline6)
        extra_lines.append(f"[Snell6] {sline6}")

if flag("P_ARGO") and argo_domain:
    argo_targets = [
        (argo_domain, "Argo默认"),
        ("cf.090227.xyz", "优选090227"),
        ("cloudflare.182682.xyz", "优选182682"),
        ("saas.sin.fan", "优选saas"),
        ("cf.877774.xyz", "优选877774"),
        ("skk.moe", "优选skk"),
    ]
    ech_snip = """
    ech-opts:
      enable: true
      query-server-name: cloudflare-ech.com""" if enable_ech else ""

    for d, label in argo_targets:
        # 1) VMess-WS (兼容性最好)
        pnm = f"{node_tag}-VMess-{label}"
        vm_obj = {
            "v": "2",
            "ps": pnm,
            "add": d,
            "port": "443",
            "id": e["uuid_argo_vm"],
            "aid": "0",
            "scy": "auto",
            "net": "ws",
            "type": "none",
            "host": argo_domain,
            "path": f"/{e['urlpath_vm']}?ed=2048",
            "tls": "tls",
            "sni": argo_domain
        }
        vm_b64 = base64.b64encode(json.dumps(vm_obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")).decode("ascii")
        nodes.append(f"vmess://{vm_b64}")

        blk_vm_base = proxy_block(pnm, "vmess", d, 443,
            f"uuid: {e['uuid_argo_vm']}", "alterId: 0", "cipher: auto", "tls: true", "udp: true",
            f"tfo: {tfo_bool}", f"servername: {argo_domain}{{ECH}}", *ws_fields(e['urlpath_vm']), quote_server=False)
        add_proxy(pnm, blk_vm_base.replace("{ECH}", ech_snip), is_legacy=True, block_legacy=blk_vm_base.replace("{ECH}", ""))

        # 2) VLESS-WS
        pnv = f"{node_tag}-VLESS-{label}"
        nodes.append(
            f"vless://{e['uuid_argo_vl']}@{d}:443?encryption=none&security=tls"
            f"&sni={argo_domain}&type=ws&host={argo_domain}&path=%2F{e['urlpath_vl']}%3Fed%3D2048#{pnv}"
        )
        blk_vl_base = proxy_block(pnv, "vless", d, 443,
            f"uuid: {e['uuid_argo_vl']}", "tls: true", "udp: true", f"tfo: {tfo_bool}",
            f"servername: {argo_domain}{{ECH}}", *ws_fields(e['urlpath_vl']), quote_server=False)
        add_proxy(pnv, blk_vl_base.replace("{ECH}", ech_snip), is_legacy=True, block_legacy=blk_vl_base.replace("{ECH}", ""))

        # 3) Trojan-WS
        pnt = f"{node_tag}-Trojan-{label}"
        nodes.append(
            f"trojan://{e['uuid_argo_tr']}@{d}:443?security=tls&sni={argo_domain}"
            f"&type=ws&host={argo_domain}&path=%2F{e['urlpath_tr']}%3Fed%3D2048#{pnt}"
        )
        blk_tr_base = proxy_block(pnt, "trojan", d, 443,
            f"password: \"{e['uuid_argo_tr']}\"", "udp: true", f"tfo: {tfo_bool}", f"sni: {argo_domain}{{ECH}}",
            *ws_fields(e['urlpath_tr']), quote_server=False)
        add_proxy(pnt, blk_tr_base.replace("{ECH}", ech_snip), is_legacy=True, block_legacy=blk_tr_base.replace("{ECH}", ""))

def build_clash_yaml(blocks, names):
    header = """mixed-port: 7890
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
"""
    sel_lines = "\n".join(f'      - "{n}"' for n in names)
    footer = f"""

proxy-groups:
  - name: 🚀 节点选择
    type: select
    proxies:
      - ⚡ 自动测速
{sel_lines}
  - name: ⚡ 自动测速
    type: url-test
    url: https://www.gstatic.com/generate_204
    interval: 300
    tolerance: 50
    proxies:
{sel_lines}
  - name: 🎯 全球直连
    type: select
    proxies:
      - DIRECT

rules:
  - GEOIP,LAN,DIRECT,no-resolve
  - DOMAIN-SUFFIX,cn,🎯 全球直连
  - GEOIP,CN,🎯 全球直连
  - MATCH,🚀 节点选择
"""
    return header + "\n".join(blocks) + footer

with open(f"{work_dir}/nodes.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(nodes) + ("\n" if nodes else ""))

with open(f"{work_dir}/surge.conf", "w", encoding="utf-8") as f:
    f.write("\n".join(surge_lines) + ("\n" if surge_lines else ""))

with open(f"{work_dir}/extra_lines.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(extra_lines) if extra_lines else "无额外独立参数")

with open(f"{work_dir}/clash.yaml", "w", encoding="utf-8") as f:
    f.write(build_clash_yaml(modern_blocks, modern_names))

naive_path = f"{work_dir}/clash-naive.yaml"
if naive_names:
    with open(naive_path, "w", encoding="utf-8") as f:
        f.write(build_clash_yaml(modern_blocks + naive_blocks, modern_names + naive_names))
elif os.path.exists(naive_path):
    os.remove(naive_path)

legacy_path = f"{work_dir}/clash-legacy.yaml"
if legacy_names:
    with open(legacy_path, "w", encoding="utf-8") as f:
        f.write(build_clash_yaml(legacy_blocks, legacy_names))
    print("1")
else:
    if os.path.exists(legacy_path):
        os.remove(legacy_path)
    print("0")
PYEOF
)

    base64 "${WORK_DIR}/nodes.txt" | tr -d '\n' > "${WORK_DIR}/sub.txt"
    local sub_token
    sub_token=$(get_or_create_sub_token)
    rm -rf "$WEB_ROOT"
    mkdir -p "${WEB_ROOT}/${sub_token}"
    for fname in nodes.txt sub.txt clash.yaml clash-legacy.yaml clash-naive.yaml surge.conf; do
        [ -f "${WORK_DIR}/${fname}" ] && cp -f "${WORK_DIR}/${fname}" "${WEB_ROOT}/${sub_token}/" 2>/dev/null || true
    done

    # IP 证书加密订阅: 默认关; NAT/80 不可达/签发失败降级明文并强警告
    local sub_https_active=0
    if [ "$(resolve_sub_https)" = "1" ]; then
        local https_skip
        https_skip=$(sub_https_skip_reason "$VPS_MODE" "$server_ip")
        if [ -n "$https_skip" ]; then
            echo -e "  ${YELLOW}提示：${https_skip}, IP 证书加密订阅已跳过, 订阅为明文 HTTP, 请优先 nyx qr 扫码。${NC}"
            nyx_setting_set "SUB_HTTPS_ENABLED" "0"
        elif issue_ip_certificate "$server_ip"; then
            sub_https_active=1
            nyx_setting_set "SUB_HTTPS_ENABLED" "1"
        else
            echo -e "  ${YELLOW}警告：IP 证书签发失败, 订阅降级明文 HTTP。导入后请立即 nyx sub-off, 或改用 nyx qr 扫码。${NC}"
            nyx_setting_set "SUB_HTTPS_ENABLED" "0"
        fi
    else
        nyx_setting_set "SUB_HTTPS_ENABLED" "0"
    fi

    show_progress 97 "正在启动安全订阅服务..."
    start_sub_server "$sub_port" "$sub_token" "$SUB_TIMEOUT"

    local sub_host=""
    if [ -n "$server_ip" ]; then sub_host="$server_ip"
    elif [ -n "$server_ipv6" ]; then sub_host="$(url_host_for_ip "$server_ipv6")"
    else sub_host="${argo_domain:-127.0.0.1}"; fi

    local scheme="http"
    [ $sub_https_active -eq 1 ] && scheme="https"
    local sub_url="${scheme}://${sub_host}:${sub_port}/${sub_token}/sub.txt"
    local clash_url="${scheme}://${sub_host}:${sub_port}/${sub_token}/clash.yaml"
    local clash_legacy_url="${scheme}://${sub_host}:${sub_port}/${sub_token}/clash-legacy.yaml"
    local clash_naive_url="${scheme}://${sub_host}:${sub_port}/${sub_token}/clash-naive.yaml"
    # 一键导入 URL 的 query 内 IPv6 方括号需百分号编码, 部分客户端不接受裸括号
    local clash_import_url="$clash_url"
    case "$sub_host" in
        \[*\]) clash_import_url="${scheme}://%5B${server_ipv6}%5D:${sub_port}/${sub_token}/clash.yaml" ;;
    esac
    local cert_desc="自签名证书 (${TLS_SNI})"
    [ $TLS_IS_OFFICIAL -eq 1 ] && cert_desc="ACME 正式证书 (${TLS_SNI}，已配置自动续期)"
    local hop_desc="未开启"
    [ $hy2_hop_active -eq 1 ] && hop_desc="UDP ${hy2_hop_start}-${hy2_hop_end} -> ${p_hy2} (请确认云安全组已放行该区间)"
    local obfs_desc="关闭"
    [ "${hy2_obfs_active:-0}" = "1" ] && obfs_desc="salamander 已开启 (旧客户端配置需重新导入)"
    local ech_desc="关闭 (默认稳态)"
    [ "${ENABLE_ECH:-0}" = "1" ] && ech_desc="已开启 (仅现代版 clash.yaml)"
    local warp_desc="关闭"
    if [ "${warp_active:-0}" = "1" ]; then
        warp_desc="已开启 ($(warp_domain_desc); 其余直连)"
    fi
    local sub_mode_desc="限时 15 分钟自动关闭 (建议导入后立刻执行 nyx sub-off)"
    [ "$SUB_TIMEOUT" -eq 0 ] && sub_mode_desc="长期常驻运行 (可用 nyx sub-off 随时关闭)"
    if [ $sub_https_active -eq 1 ]; then
        sub_mode_desc="${sub_mode_desc} | HTTPS (IP 证书, 自动续期)"
    else
        sub_mode_desc="${sub_mode_desc} | 明文 HTTP (优先 nyx qr 扫码)"
    fi

    local legacy_excluded="AnyTLS/Mieru/Sudoku/ECH"
    [ "${NAIVE_ACTIVE:-0}" = "1" ] && legacy_excluded="${legacy_excluded}/Naive"
    local legacy_block=""
    if [ "$legacy_generated" = "1" ]; then
        legacy_block="5. 旧版安卓 Clash Meta (v2.8~v2.10) / 老内核专用兼容订阅 (自动剔除 ${legacy_excluded}):
${clash_legacy_url}"
    else
        legacy_block="5. 老客户端兼容订阅: 当前仅选择了现代新协议，无传统兼容节点，已跳过生成 clash-legacy.yaml。"
    fi

    local naive_block=""
    if [ "${NAIVE_ACTIVE:-0}" = "1" ]; then
        naive_block="  - NaiveProxy : ${NAIVE_RESOLVED_DOMAIN}:${p_naive} (TCP HTTP/2, 非 443 伪装弱一截仍为真 TLS+h2; 请确认云安全组已放行 TCP ${p_naive})
  - Naive客户端 : 支持 Shadowrocket >=2.2.79、Mihomo 内核 >=v1.19.36 (独立订阅 clash-naive.yaml, 见下方链接 6); 不支持 Clash Verge Rev 当前捆绑内核 (导入含 Naive 的订阅会整份校验失败)、FlClash 官方版 (未提 Naive 支持)、Surge。主订阅 clash.yaml 不含 Naive, 现有客户端零影响; nodes.txt 链接兼容性有限。启用代价: 必须有自有域名与正式证书, 非 443 端口, UDP 经 UoT 转发。
"
    elif [ "${P_NAIVE:-0}" = "1" ] && [ -n "${NAIVE_SKIP_REASON:-}" ]; then
        naive_block="  - NaiveProxy : 已跳过 (${NAIVE_SKIP_REASON})
"
    fi

    local naive_sub_block=""
    if [ "${NAIVE_ACTIVE:-0}" = "1" ]; then
        naive_sub_block="
6. NaiveProxy 独立订阅 (含全部节点; 仅 Mihomo 内核 >=v1.19.36 等支持 naive 的客户端导入, 旧内核导入会整份校验失败):
${clash_naive_url}
"
    fi

    # 部署结尾健康检查: 逐服务验活, 结果写入汇总顶部 (不再只追加末尾)
    local health_ok=0 health_fail="" health_desc="未检测 (无 systemd)"
    if has_systemd; then
        sleep 2
        local u
        for u in $(expected_units); do
            if systemctl is-active --quiet "${u}.service"; then
                health_ok=$((health_ok + 1))
            else
                health_fail="${health_fail} ${u}"
            fi
        done
        if [ -n "$health_fail" ]; then
            health_desc="${health_ok} 个服务运行中, 异常:${health_fail} (排查: journalctl -u <服务名> -n 50 --no-pager, 或 nyx doctor)"
        elif [ $health_ok -gt 0 ]; then
            health_desc="${health_ok} 个服务全部运行中"
        fi
    fi
    local snap_sb_ver snap_cf_ver
    read -r snap_sb_ver snap_cf_ver <<EOF2
$(installed_core_versions)
EOF2

    cat > "${WORK_DIR}/info.txt" <<EOF
============================ Nyx v${NYX_VERSION} 部署汇总 ============================
[VPS 快照]
  - 系统     : $(vps_os_pretty) | 内核 $(uname -r 2>/dev/null || echo 未知) | $(uname -m 2>/dev/null || echo 未知) | $(vps_virt)
  - 资源     : CPU $(preflight_cpu_cores)核 | 内存 $(vps_mem_used_mb)/$(preflight_mem_mb)MB | 磁盘可用 $(($(preflight_disk_mb) / 1024))GB | 运行 $(vps_uptime_label)
  - 核心     : sing-box ${snap_sb_ver} (锁定 ${PIN_SINGBOX_VER}) | cloudflared ${snap_cf_ver} (锁定 ${PIN_CLOUDFLARED_VER})
  - 健康检查 : ${health_desc}
  - 时间同步 : $(time_sync_label)
[系统与网络配置]
  - 内核调优 : 拥塞控制 $(current_congestion_control || echo 未知) + FQ + 自适应大缓冲 + MTU探测 | TFO=${ENABLE_TFO}
  - 地址族   : $(addr_family_label "$server_ip" "$server_ipv6")${server_ip:+ | IPv4=${server_ip}}${server_ipv6:+ | IPv6=${server_ipv6}}
  - 出站策略 : ${OUTBOUND_STRATEGY} | ECH=${ech_desc}
  - 伪装域名 : Reality=${REALITY_SNI} | 证书=${cert_desc}
  - Argo模式 : ${argo_mode_desc}
  - Hy2 跳跃 : ${hop_desc}
  - Hy2 混淆 : ${obfs_desc}
  - WARP解锁 : ${warp_desc}
${naive_block}  - 开机自启 : $(has_systemd && echo "已注册 Systemd 服务 (VPS重启自动恢复)" || echo "后台守护模式")
  - 订阅策略 : ${sub_mode_desc}

[客户端提示 (有限测试, 非兼容保证)]
  iOS 可优先尝试 Shadowrocket 或 Karing; Android 可优先尝试 Karing (FlClash 备选); PC 可优先尝试 Clash Verge Rev。

[通用 URI 单节点链接 (推荐直接复制或运行 nyx qr 终端扫码，免明文HTTP传输)]
$(cat "${WORK_DIR}/nodes.txt")

[额外参数明细 (Snell / Mieru / Sudoku)]
$(cat "${WORK_DIR}/extra_lines.txt")

============================ 订阅导入链接 ============================
1. 通用在线订阅 (v2rayN / v2rayNG / Shadowrocket / Karing / NekoBox):
${sub_url}

2. 一键深度导入:
sub://${sub_url}

3. Clash Verge Rev / 新版 CMFA (v2.11+) / FlClash 一键导入:
clash://install-config?url=${clash_import_url}

4. Clash / Mihomo 现代全功能 YAML 直链:
${clash_url}

${legacy_block}
${naive_sub_block}
============================ 快捷运维管理 ============================
  输入 nyx 打开中文运维面板 | 输入 nyx qr 生成节点终端二维码 | 输入 nyx sub-off 立即关停订阅
  CLI: nyx {menu|qr|sni|info|status|sub-on|sub-off|restart|update|self-update|outbound|backup [路径]|restore [--check] <文件>|doctor [--sni]|version|install|uninstall}
========================================================================
EOF
    chmod 600 "${WORK_DIR}/info.txt"
    rm -f "${WORK_DIR}/extra_lines.txt"
    if [ -n "$health_fail" ]; then
        echo -e "\n${YELLOW}⚠ 部署完成但以下服务未处于运行状态:${health_fail}${NC}"
        echo -e "  排查: journalctl -u <服务名> -n 50 --no-pager ; 或运行 nyx doctor 查看诊断。"
    fi

    show_progress 100 "全部所选协议部署完成！"
    sleep 0.5
    clear
    cat "${WORK_DIR}/info.txt"
}

# ------------------------------------------------------------------------------
# VPS 本机信息与时间同步 (v1.0.7: 只读本机, 不联网; 失败降级未知, 不阻断面板)
# ------------------------------------------------------------------------------
time_sync_state() {
    # 输出 synced|unsynced|unknown; NYX_TIME_SYNC_OVERRIDE 供 tests 注入
    case "${NYX_TIME_SYNC_OVERRIDE:-}" in
        synced|unsynced|unknown) echo "$NYX_TIME_SYNC_OVERRIDE"; return 0 ;;
    esac
    local v=""
    if command -v timedatectl >/dev/null 2>&1; then
        v=$(timedatectl show -p NTPSynchronized --value 2>/dev/null | tr -d ' \r\n')
        [ "$v" = "yes" ] && { echo synced; return 0; }
        [ "$v" = "no" ] && { echo unsynced; return 0; }
        if timedatectl status 2>/dev/null | grep -qi 'system clock synchronized: yes'; then
            echo synced; return 0
        fi
    fi
    if command -v chronyc >/dev/null 2>&1; then
        if chronyc tracking 2>/dev/null | grep -qi 'Leap status.*Normal'; then
            echo synced; return 0
        fi
    fi
    echo unknown
}

time_sync_label() {
    case "$(time_sync_state)" in
        synced) echo "已同步" ;; unsynced) echo "未同步" ;; *) echo "未知" ;;
    esac
}

vps_os_pretty() {
    local f="${NYX_OS_RELEASE_FILE:-/etc/os-release}" v=""
    [ -f "$f" ] && v=$(grep -m1 '^PRETTY_NAME=' "$f" 2>/dev/null | cut -d= -f2- | tr -d '"\r')
    echo "${v:-未知系统}"
}

vps_virt() {
    local v=""
    command -v systemd-detect-virt >/dev/null 2>&1 && v=$(systemd-detect-virt 2>/dev/null || true)
    case "$v" in ""|none) echo "未知" ;; *) echo "$v" ;; esac
}

vps_mem_used_mb() {
    awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {if (t>0 && a>=0) print int((t-a)/1024); else print 0}' \
        "${NYX_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null || echo 0
}

vps_uptime_label() {
    local sec
    sec=$(awk '{print int($1)}' "${NYX_UPTIME_FILE:-/proc/uptime}" 2>/dev/null || echo "")
    case "$sec" in ''|*[!0-9]*) echo "未知"; return 0 ;; esac
    if [ "$sec" -ge 86400 ]; then echo "$((sec / 86400))天"
    elif [ "$sec" -ge 3600 ]; then echo "$((sec / 3600))小时"
    else echo "$((sec / 60))分钟"; fi
}

# 本机地址 (只读网卡/路由, 不联网查询); NYX_LOCAL_IPV4/6 供 tests 注入
local_ipv4() {
    if [ -n "${NYX_LOCAL_IPV4:-}" ]; then echo "$NYX_LOCAL_IPV4"; return 0; fi
    ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}'
}

local_ipv6() {
    if [ -n "${NYX_LOCAL_IPV6:-}" ]; then echo "$NYX_LOCAL_IPV6"; return 0; fi
    local cand
    for cand in $(ip -6 addr show scope global 2>/dev/null | grep inet6 | awk '{print $2}' | cut -d/ -f1); do
        if is_usable_ipv6 "$cand"; then echo "$cand"; return 0; fi
    done
    echo ""
}

mask_ipv4() {
    case "${1:-}" in
        *.*.*.*) echo "$(echo "$1" | cut -d. -f1-2).*.*" ;;
        *) echo "无" ;;
    esac
}

mask_ipv6() {
    case "${1:-}" in
        *:*)
            local head
            head=$(echo "$1" | cut -d: -f1-2)
            echo "${head}:*:*:*:*:*:*" ;;
        *) echo "无" ;;
    esac
}

installed_core_versions() {
    # 输出 "sing-box版本 cloudflared版本", 未安装为 -
    local sb="-" cf="-"
    [ -x "${WORK_DIR}/sing-box" ] && sb=$("${WORK_DIR}/sing-box" version 2>/dev/null | head -n 1 | awk '{print $3}')
    [ -x "${WORK_DIR}/cloudflared" ] && cf=$("${WORK_DIR}/cloudflared" --version 2>/dev/null | awk '{print $3}')
    echo "${sb:--} ${cf:--}"
}

# ------------------------------------------------------------------------------
# 实时状态概览卡片 & 分组式中文运维面板 (无右边框，防多终端错位)
# ------------------------------------------------------------------------------
print_status_card() {
    local sb_st="${DIM}○ 未安装${NC}"
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-singbox\.service"; then
        if systemctl is-active --quiet nyx-singbox.service; then
            sb_st="${GREEN}● sing-box${NC}"
        else
            sb_st="${RED}● sing-box(停)${NC}"
        fi
    fi

    local argo_st="${DIM}○ 未启用${NC}"
    if has_systemd && systemctl list-unit-files 2>/dev/null | grep -q "^nyx-cloudflared\.service"; then
        local atype="临时"
        grep -q "固定隧道" "${WORK_DIR}/info.txt" 2>/dev/null && atype="固定"
        if systemctl is-active --quiet nyx-cloudflared.service; then
            argo_st="${GREEN}● argo(${atype})${NC}"
        else
            argo_st="${RED}● argo(停)${NC}"
        fi
    fi

    local sub_st="${DIM}○ 已关闭 (安全)${NC}"
    if has_systemd && systemctl is-active --quiet nyx-sub.service 2>/dev/null; then
        sub_st="${YELLOW}▲ 常驻开放${NC}"
    elif [ -f "${WORK_DIR}/nyx-sub.pid" ]; then
        local spid
        spid=$(cat "${WORK_DIR}/nyx-sub.pid" 2>/dev/null)
        if [[ "$spid" =~ ^[0-9]+$ ]] && kill -0 "$spid" 2>/dev/null; then
            sub_st="${YELLOW}▲ 临时开放${NC}"
        fi
    fi

    local cur_sni="未配置" cur_ob="prefer_ipv4"
    if [ -f "${WORK_DIR}/singbox.json" ]; then
        read -r cur_sni cur_ob < <(python3 - "${WORK_DIR}/singbox.json" <<'PYEOF' 2>/dev/null || echo "未配置 prefer_ipv4"
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
sni = "未配置"
for ib in d.get("inbounds", []):
    sn = ib.get("tls", {}).get("server_name", "")
    if sn:
        sni = sn
        break
ob = "prefer_ipv4"
for o in d.get("outbounds", []):
    if o.get("tag") == "direct":
        ob = o.get("domain_resolver", {}).get("strategy", ob)
        break
print(sni, ob)
PYEOF
)
    fi

    local ports_brief="无直连端口"
    if [ -f "${CONF_DIR}/opened_ports.list" ]; then
        local sub_p=""
        [ -f "${CONF_DIR}/ports.env" ] && sub_p=$(grep "^SUB_PORT=" "${CONF_DIR}/ports.env" 2>/dev/null | tail -n 1 | cut -d= -f2)
        ports_brief=$(grep -v "^${sub_p:-0}/" "${CONF_DIR}/opened_ports.list" 2>/dev/null | head -n 4 | tr '\n' ' ' | sed 's/ $//')
        [ -z "$ports_brief" ] && ports_brief="仅隧道"
    fi

    local cc_now mem_total mem_used disk_mb sb_ver cf_ver warp_line=""
    cc_now=$(current_congestion_control)
    mem_total=$(preflight_mem_mb); mem_used=$(vps_mem_used_mb); disk_mb=$(preflight_disk_mb)
    read -r sb_ver cf_ver <<EOF
$(installed_core_versions)
EOF
    if [ "$(nyx_setting_get WARP_UNLOCK_ENABLED)" = "1" ]; then
        warp_line="    WARP: $(warp_domain_desc)"
    fi
    local saveip_line=""
    [ "$(nyx_setting_get SAVE_IP_ENABLED)" = "1" ] && saveip_line="    出口: ${YELLOW}▲ save-ip 全局 WARP${NC}"
    panel_top "VPS 与运行状态"
    panel_row "${BRAND}系统${NC}  $(vps_os_pretty) · 内核 $(uname -r 2>/dev/null || echo 未知) · $(uname -m 2>/dev/null || echo 未知) · $(vps_virt) · 拥塞控制 ${cc_now:-未知}"
    panel_row "${BRAND}资源${NC}  CPU $(preflight_cpu_cores)核 · 内存 ${mem_used}/${mem_total}MB · 磁盘可用 $((disk_mb / 1024))GB · 运行 $(vps_uptime_label)"
    panel_row "${BRAND}网络${NC}  IPv4 $(mask_ipv4 "$(local_ipv4)") · IPv6 $(mask_ipv6 "$(local_ipv6)") · 出站 ${cur_ob} · 时间$(time_sync_label)"
    panel_row "${BRAND}核心${NC}  sing-box ${sb_ver} (锁定 ${PIN_SINGBOX_VER}) · cloudflared ${cf_ver} (锁定 ${PIN_CLOUDFLARED_VER})"
    local sub_ep; sub_ep=$(sub_endpoint_label)
    if [ -n "$sub_ep" ]; then
        panel_row "${BRAND}服务${NC}  ${sb_st}    隧道 ${argo_st}${warp_line}${saveip_line}"
        local sub_left; sub_left=$(sub_remaining_label)
        panel_row "${BRAND}订阅${NC}  ${sub_ep}    ${sub_st}${sub_left:+    ${DIM}${sub_left}${NC}}"
    else
        panel_row "${BRAND}服务${NC}  ${sb_st}    隧道 ${argo_st}    订阅 ${sub_st}${warp_line}${saveip_line}"
    fi
    panel_row "${BRAND}伪装${NC}  SNI ${CYAN}${cur_sni}${NC}    端口 ${DIM}${ports_brief}${NC}"
    panel_row "${DIM}客户端提示 (有限测试): iOS Shadowrocket/Karing · Android Karing · PC Clash Verge Rev${NC}"
    panel_bottom 72
}

show_management_menu() {
    while true; do
        clear
        print_banner
        print_status_card
        echo ""
        if [ "$(term_width)" -ge 80 ]; then
            echo -e "  ${BRAND}◆ 核心运维${NC}"
            echo -e "   ${YELLOW} 1.${NC} 查看节点链接与订阅地址        ${YELLOW} 2.${NC} ${GREEN}终端扫码导入单节点 (免HTTP)${NC}"
            echo -e "   ${YELLOW} 3.${NC} 服务状态与防火墙端口明细      ${YELLOW} 4.${NC} 临时开启订阅 (15分钟关闭)"
            echo -e "   ${YELLOW} 5.${NC} 立即关闭订阅并封堵端口        ${YELLOW} 6.${NC} 重启所有代理服务"
            echo ""
            echo -e "  ${BRAND}◆ 协议与网络${NC}"
            echo -e "   ${YELLOW} 7.${NC} ${CYAN}伪装域名 (SNI) 优选与热更换${NC}   ${YELLOW} 8.${NC} 切换出站优先级 (v4/v6)"
            echo -e "   ${YELLOW} 9.${NC} 重新选择协议与配置 (保留凭证)  ${YELLOW}10.${NC} 出口救援 (nyx save-ip)"
            echo ""
            echo -e "  ${BRAND}◆ 系统维护${NC}"
            echo -e "  ${YELLOW}11.${NC} 更新核心 (Sing-box / Argo)   ${YELLOW}12.${NC} 检查版本与在线自更新 Nyx"
            echo -e "  ${YELLOW}13.${NC} 备份配置 (nyx backup)        ${YELLOW}14.${NC} 从备份恢复配置 (nyx restore)"
            echo -e "  ${YELLOW}15.${NC} 只读诊断 (nyx doctor)"
            echo -e "  ${RED}16.${NC} 彻底卸载并回滚规则（含清理报告）        ${DIM}0. 退出面板${NC}"
        else
            # 窄终端单列, 避免双列折行乱版
            echo -e "  ${BRAND}◆ 核心运维${NC}"
            echo -e "   ${YELLOW} 1.${NC} 查看节点链接与订阅地址"
            echo -e "   ${YELLOW} 2.${NC} ${GREEN}终端扫码导入单节点 (免HTTP)${NC}"
            echo -e "   ${YELLOW} 3.${NC} 服务状态与防火墙端口明细"
            echo -e "   ${YELLOW} 4.${NC} 临时开启订阅 (15分钟关闭)"
            echo -e "   ${YELLOW} 5.${NC} 立即关闭订阅并封堵端口"
            echo -e "   ${YELLOW} 6.${NC} 重启所有代理服务"
            echo -e "  ${BRAND}◆ 协议与网络${NC}"
            echo -e "   ${YELLOW} 7.${NC} ${CYAN}伪装域名 (SNI) 优选与热更换${NC}"
            echo -e "   ${YELLOW} 8.${NC} 切换出站优先级 (v4/v6)"
            echo -e "   ${YELLOW} 9.${NC} 重新选择协议与配置 (保留凭证)"
            echo -e "  ${YELLOW}10.${NC} 出口救援 (nyx save-ip)"
            echo -e "  ${BRAND}◆ 系统维护${NC}"
            echo -e "  ${YELLOW}11.${NC} 更新核心 (Sing-box / Argo)"
            echo -e "  ${YELLOW}12.${NC} 检查版本与在线自更新 Nyx"
            echo -e "  ${YELLOW}13.${NC} 备份配置 (nyx backup)"
            echo -e "  ${YELLOW}14.${NC} 从备份恢复配置 (nyx restore)"
            echo -e "  ${YELLOW}15.${NC} 只读诊断 (nyx doctor)"
            echo -e "  ${RED}16.${NC} 彻底卸载并回滚规则（含清理报告）"
            echo -e "   ${DIM}0. 退出面板${NC}"
        fi
        print_divider

        local opt=""
        prompt_read "  请选择操作 [0-16]: " opt
        echo ""
        case "$opt" in
            1) [ -f "${WORK_DIR}/info.txt" ] && cat "${WORK_DIR}/info.txt" || echo -e "${RED}暂无部署信息${NC}" ;;
            2) cmd_qr ;;
            3) cmd_status ;;
            4) cmd_sub_on 15 ;;
            5) cmd_sub_off ;;
            6) cmd_restart ;;
            7) cmd_sni_tool ;;
            8) cmd_switch_outbound ;;
            9) deploy_all ;;
            10)
                if [ "$(nyx_setting_get SAVE_IP_ENABLED)" = "1" ]; then
                    local saveip_off=""
                    prompt_read "save-ip 已启用, 是否恢复原出站策略? [y/N]: " saveip_off
                    [[ "${saveip_off:-N}" =~ ^[Yy]$ ]] && cmd_save_ip --off || cmd_save_ip
                else
                    cmd_save_ip
                fi
                ;;
            11) cmd_update_core ;;
            12)
                cmd_version
                echo ""
                local do_upd=""
                prompt_read "是否立即从 GitHub 拉取并自更新 Nyx 脚本? [y/N]: " do_upd
                [[ "${do_upd:-N}" =~ ^[Yy]$ ]] && cmd_self_update
                ;;
            13) cmd_backup ;;
            14)
                local restore_path=""
                prompt_read "请输入备份文件路径: " restore_path
                [ -n "$restore_path" ] && cmd_restore "$restore_path"
                ;;
            15) cmd_doctor ;;
            16)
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
# 主入口路由 (NYX_SOURCE_ONLY=1 时仅加载函数定义, 供 tests/ 回归测试使用)
# ------------------------------------------------------------------------------
if [ "${NYX_SOURCE_ONLY:-0}" = "1" ]; then
    return 0 2>/dev/null || exit 0
fi

case "${1:-}" in
    -v|--version|version)
        cmd_version
        exit 0
        ;;
esac

check_root

# doctor 为只读命令: 在 install_self_cli 之前路由, 不复制/下载脚本
if [ "${1:-}" = "doctor" ]; then
    shift
    cmd_doctor "$@"
    exit $?
fi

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
        qr)          cmd_qr ;;
        sni)         cmd_sni_tool ;;
        info)        [ -f "${WORK_DIR}/info.txt" ] && cat "${WORK_DIR}/info.txt" || echo -e "${RED}尚未部署，请先运行 nyx install${NC}" ;;
        status)      cmd_status ;;
        doctor)      shift; cmd_doctor "$@" ;;
        sub-on)      cmd_sub_on "${2:-15}" ;;
        sub-off)     cmd_sub_off ;;
        restart)     cmd_restart ;;
        update)      cmd_update_core ;;
        self-update) cmd_self_update ;;
        outbound)    cmd_switch_outbound ;;
        save-ip)     shift; cmd_save_ip "$@" ;;
        backup)      cmd_backup "${2:-}" ;;
        restore)     shift; cmd_restore "$@" ;;
        uninstall)   cmd_uninstall ;;
        *)
            echo -e "Nyx v${NYX_VERSION} 用法:"
            echo -e "  nyx {menu|install|qr|sni|info|status|doctor [--sni]|sub-on [分钟]|sub-off|restart|update|self-update|outbound|backup [路径]|restore [--check] <文件>|save-ip [--off]|version|uninstall}"
            exit 1
            ;;
    esac
fi
