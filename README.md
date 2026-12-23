<div align="center">

```text
   _   _
  | \ | |_   ___  __
  |  \| | | | \ \/ /   Nyx Modular Proxy Suite
  | |\  | |_| |>  <    Stealth · Modular · Fast
  |_| \_|\__, /_/\_\
         |___/
```

# Nyx

**面向普通 Linux VPS 的零域名友好、纯单核极简、默认反指纹且全端兼容的代理部署与运维套件**

[![Version](https://img.shields.io/badge/Version-v1.0.3-7c3aed?style=flat-square)](https://github.com/zwaxdapkun/Nyx/releases)
[![Core](https://img.shields.io/badge/Core-Sing--box%201.12%2B%20%7C%20Argo-0ea5e9?style=flat-square)](https://github.com/SagerNet/sing-box)
[![Platform](https://img.shields.io/badge/OS-Debian%20%7C%20Ubuntu%20%7C%20CentOS%20%7C%20Alpine-10b981?style=flat-square)](#)
[![Arch](https://img.shields.io/badge/Arch-amd64%20%7C%20arm64%20%7C%20armv7%20%7C%20386-f59e0b?style=flat-square)](#)

[快速开始](#-快速开始) · [系统架构](#-系统架构) · [协议与客户端兼容](#-协议与客户端兼容矩阵) · [运维面板与命令](#-运维命令与管理面板) · [更新日志](#-版本迭代记录)

</div>

---

## ✨ 为什么选择 Nyx？

常规代理部署工具往往走向两个极端：要么将十余种协议一股脑塞进服务器导致端口暴露面大、卸载残留多，要么强绑定域名与复杂反代架构而抬高使用门槛。

**Nyx** 专为 **常规 VPS、普通 Linux VPS 与 NAT 小鸡** 设计，坚守 **纯单核极简、按需组装、默认反指纹、新老客户端兼容与可验证回滚** 五大工程准则：

* 🧩 **零域名开箱 + 有域名平滑进阶**：无需域名即可跑通纯 TCP 高稳直连与 Argo 三路径兜底；拥有自有域名时可无缝启用 ACME 正式证书与固定 Argo 隧道，无需更换整套架构。
* 🧬 **默认反静态指纹加固**：摒弃“千机一面”的默认模板——每台服务器独立生成离散随机端口、随机凭证、随机隧道路径与**单机动态随机 AnyTLS 填充策略 (`padding_scheme`)**；自动剔除高频公共靶点 SNI，并在标准 `443` 端口空闲时优先提示复用。
* 🕵️ **内置自主 SNI 智能优选引擎**：零外部脚本依赖，集成全球 30 独立大站并发测速、本机 `/24` 同网段冷门邻居扫描与自定义域名 4 重体检（TLS 1.3 / ALPN `h2` / `X25519` / 证书合规），支持不改端口与密钥的**无损热更换**。
* 📱 **双 YAML 兼容订阅 + 终端安全扫码**：同步输出 **`clash.yaml`**（现代全功能版）与 **`clash-legacy.yaml`**（自动剔除 AnyTLS/Mieru/Sudoku/ECH，解决旧版安卓 Clash Meta 导入即整份报错的痛点）；内置纯 Python 终端二维码（`nyx qr`），无需公网明文 HTTP 订阅即可直接扫码导入。
* 🧹 **按需模块化与可验证卸载**：未勾选的协议不下载二进制、不放行端口、不拉起进程；原生适配 Sing-box 1.12+ 规范，全组件托管至 `systemd` 开机自启，卸载时按台账撤回防火墙与端口跳跃规则并逐条校验，输出三段式清理报告（已清理 / 保留项及原因 / 清理失败）。

---

## 🏗️ 系统架构

```mermaid
flowchart LR
    Client["全平台客户端<br/>(Clash Verge / CMFA / Shadowrocket / v2rayN)"]

    subgraph Direct["直连 TCP 抗封锁通道"]
        RV["VLESS-Reality-Vision<br/>(优先 443 / 随机端口)"]
        AT["AnyTLS (可选)<br/>(单机随机 Padding)"]
    end

    subgraph Argo["单 Argo 隧道三路径复用"]
        CF["Cloudflare 边缘 / 优选域名"]
        AR["nyx-argo-router<br/>(本机路径分流器)"]
        VM["VMess-WS (全端兼容)"]
        VL["VLESS-WS"]
        TR["Trojan-WS"]
    end

    SB["Sing-box 1.12+ 核心<br/>(local DNS · domain_resolver · BBR+FQ)"]

    Client --> RV & AT --> SB
    Client --> CF --> AR
    AR --> VM & VL & TR --> SB
```

---

## 🚀 快速开始

### 1. 交互式一键部署（推荐）

使用 `root` 权限登录普通 Linux VPS，执行：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh)
```

> [!TIP]
> 常规 VPS 与一般跨境线路建议直接按回车选择默认的 **方案 A（VLESS-Reality-Vision + Argo 三路径：VMess / VLESS / Trojan）**，纯 TCP 高稳，兼容主流新老全平台客户端（旧版安卓 Clash Meta 请用 `clash-legacy.yaml`）。

### 2. 无交互极客一行流（支持自动优选 SNI 与优先 443）

```bash
AUTO_MODE=1 PROTOCOLS="A" SNI="auto" PREFER_443=1 bash <(curl -fsSL https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh)
```

> [!WARNING]
> 为避免配置参数经明文 HTTP 长期暴露在公网，建议优先在 SSH 终端运行 **`nyx qr`** 直接扫码导入单节点；若使用在线订阅导入，导入完毕后请立即执行 **`nyx sub-off`** 关闭订阅端口。

---

## 📦 预设方案与协议矩阵

### 场景化快捷方案

| 方案 | 组合定位 | 包含协议 | 推荐人群与特点 |
| :---: | :--- | :--- | :--- |
| **A** *(默认)* | **全平台高稳纯 TCP** | `VLESS-Reality-Vision` + `Argo 三路径 (VMess/VLESS/Trojan)` | 零 UDP 波动风险，兼容主流新老客户端 |
| **B** | **现代双 TCP 抗特征** | `VLESS-Reality-Vision` + `AnyTLS` + `Argo 三路径` | 增加第二条随机填充 TCP 备线，附带老版兼容订阅 |
| **C** | **极简直连 + 可选加速** | `VLESS-Reality-Vision` + `AnyTLS` + `Hysteria2` | 适合对 UDP 较友好的线路，Hysteria2 作为可选加速 |
| **D** | **自定义按需多选** | 10 种协议自由勾选 | 进阶按需组装，绝不安装未勾选组件 |

### 协议 × 客户端兼容矩阵

| 协议组合 | 传输层 | Clash Verge Rev / FlClash | 安卓 Clash Meta (CMFA) | Shadowrocket (iOS) | v2rayN / v2rayNG | 备注 |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **VLESS-Reality-Vision** | TCP | ✅ | ✅ | ✅ | ✅ | 日常主力直连，免证书高抗封锁 |
| **Argo: VMess-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | **全平台兜底路径**，AEAD (`alterId: 0`) |
| **Argo: VLESS-WS / Trojan-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | 与 VMess 共用单隧道，零额外开销 |
| **AnyTLS** | TCP | ✅ | ⚠️ 需 `v2.11+` | ⚠️ 需 `v2.2.80+` | ⚠️ 需 Sing-box 内核 | 单机动态随机 Padding；旧版 CMFA 请用兼容订阅 |
| **Hysteria2 / TUIC v5** | QUIC/UDP | ✅ | ✅ | ✅ | ✅ | 可选 UDP 加速，受部分移动网络策略影响 |
| **Snell v4 / Mieru / Sudoku** | TCP | ✅ (Mihomo) | ⚠️ 部分支持 | ⚠️ 仅 Snell | ❌ | 独立按需进程，面向进阶场景 |

> [!IMPORTANT]
> 选择 **方案 B** 或自定义勾选 `AnyTLS` / `Mieru` / `Sudoku` 时，Nyx 会并行输出 **`clash.yaml`**（现代全功能版）与 **`clash-legacy.yaml`**（自动过滤新协议与 ECH 字段）。使用旧版安卓 Clash Meta（`v2.8–v2.10`）请直接导入 `clash-legacy.yaml`，避免因不识别新字段导致整份订阅加载失败。

---

## 🛠️ 运维命令与管理面板

安装完成后，全局命令 `nyx` 自动注册至 `/usr/local/bin/nyx`。终端输入 `nyx` 即可呼出带顶部实时状态概览卡片的暗夜紫分组中文面板：

```text
nyx                # 呼出分组式中文运维面板 (含顶部实时运行状态概览)
nyx qr             # 生成单节点终端二维码 (纯 Python 零依赖，免明文 HTTP 安全扫码)
nyx info           # 查看所有单节点链接、现代版与老客户端兼容版订阅地址
nyx status         # 查看 Systemd 服务状态、已放行端口与端口跳跃规则
nyx sni            # 启动 SNI 智能优选引擎并无损热更换 Reality 伪装域名 (双 YAML 联动)
nyx sub-on [分钟]  # 临时开启订阅服务 (默认 15 分钟后自动关闭)
nyx sub-off        # 立即关闭订阅服务并撤回订阅端口防火墙规则
nyx restart        # 重启所有已启用的 Nyx 服务
nyx update         # 更新核心至 Nyx 锁定的已校验版本 (sha256 校验, 失败自动回滚)
nyx self-update    # 从 GitHub Release 自更新 (SHA256SUMS 校验, 拒绝降级)
nyx outbound       # 一键切换出站优先级 (IPv4优先 / IPv6优先 / 仅IPv4，含校验回滚)
nyx version        # 查看 Nyx 脚本版本、配置版本与核心组件版本
nyx install        # 重新选择协议组合 (默认保留原端口与密钥)
nyx uninstall      # 卸载并按台账回滚规则, 输出三段式清理报告
```

---

<details>
<summary>⚙️ 展开查看：无交互环境变量一览</summary>

| 环境变量 | 可选值 / 示例 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- |
| `AUTO_MODE` | `1` / `0` | `0` | 设为 `1` 开启全自动无交互部署 |
| `PROTOCOLS` | `A` / `B` / `C` 或 `"1 3 5"` | `A` | 指定预设方案或自定义协议序号 |
| `SNI` | `auto` 或 具体域名 | `www.microsoft.com` | 设为 `auto` 自动并发测速优选本机最快独立大站 |
| `PREFER_443` | `1` / `0` | `0` | TCP `443` 空闲时是否优先分配给主力直连协议 |
| `ENABLE_ECH` | `0` / `1` | `0` | 是否在现代版 `clash.yaml` 中为 Argo 节点开启 ECH |
| `CERT_MODE` | `self` / `acme` | `self` | 自签证书 或 Let's Encrypt 正式证书 |
| `ACME_DOMAIN` | `node.example.com` | 空 | `CERT_MODE=acme` 时的解析域名 |
| `ARGO_TOKEN` | Cloudflare Tunnel Token | 空 | 填写后启用固定隧道，留空为临时隧道 |
| `ARGO_DOMAIN` | `argo.example.com` | 空 | 固定 Argo 隧道绑定的域名 |
| `HY2_HOP_RANGE` | `auto` / `32000-32080` / `none` | `none` | Hysteria2 UDP 端口跳跃：`auto` 每机随机生成宽 80 区间 |
| `HY2_OBFS` | `1` / `0` | 新装 `1`，存量升级保持原值 | Hysteria2 salamander 混淆开关（开启后旧客户端配置需重新导入） |
| `ENABLE_TFO` | `0` / `1` | `0` | 是否启用 TCP Fast Open |
| `OUTBOUND_STRATEGY` | `prefer_ipv4` / `prefer_ipv6` / `ipv4_only` | `prefer_ipv4` | Sing-box 出站 IP 优先级 |
| `SUB_TIMEOUT` | `900` / `0` | `900` | 订阅服务自动关闭秒数（`0` 为常驻） |
| `KEEP_CREDS` | `1` / `0` | `1` | 重跑部署时是否保留历史端口、密钥与随机填充方案 |

</details>

<details>
<summary>📂 展开查看：系统目录与 Systemd 服务规范</summary>

* **运行目录**：`/opt/nyx/`（核心二进制、配置文件、证书、`sni_scanner.py`、`qr_term.py`、`info.txt`）
* **持久配置**：`/etc/nyx/`（`version`、`ports.env`、`creds.env`、`opened_ports.list`、`hy2_hop.conf`）
* **订阅目录**：`/var/www/nyx/<32位随机Token>/`（支持 `sub.txt` / `clash.yaml` / `clash-legacy.yaml` / `nodes.txt` / `surge.conf`）
* **内核调优**：`/etc/sysctl.d/99-nyx-net.conf`
* **Systemd 服务**：`nyx-singbox` / `nyx-argo-router` / `nyx-cloudflared` / `nyx-snell` / `nyx-sudoku` / `nyx-sub` / `nyx-hy2-hop`

</details>

---

## 🔐 可信与安全说明

Nyx 以 root 运行，请在运行前自行审查脚本。v1.0.3 起：

* **组件版本锁定 + sha256 校验**：sing-box / cloudflared / Snell / Mieru / Sudoku / acme.sh 全部锁定具体版本，下载后校验哈希才落盘，校验失败不触碰已有文件；不再追踪 `latest`，无 `curl | sh`。
* **更新带回滚**：`nyx update` 先下载校验再替换，启动验活失败自动回滚；`nyx self-update` 只走 GitHub Release 并校验 `SHA256SUMS`，拒绝降级。
* **失败可见**：部署结尾逐服务健康检查，部分失败如实汇总并给出排查命令，不无条件报成功。
* **订阅限时真关闭**：限时订阅到期自动撤回防火墙放行；仍建议导入后立即 `nyx sub-off`，或优先用 `nyx qr` 扫码。
* **卸载范围透明**：按安装标记清理（acme.sh、sysctl 快照还原、防火墙台账校验），系统依赖包、云安全组、journal 日志与客户端配置不在清理范围，报告中逐项明示。
* 漏洞报告见 [SECURITY.md](SECURITY.md)；完整变更见 [CHANGELOG.md](CHANGELOG.md)。

---

## 📋 版本迭代记录

### `v1.0.3` (2026-12-23)
* 🔐 **供应链校验**：全部组件版本锁定 + sha256 校验下载，`nyx update` 先校验后替换带回滚，`nyx self-update` 改走 Release + SHA256SUMS 并拒绝降级；告别追踪 latest 与 `curl | sh`。
* 🛡️ **Hysteria2 补强**：新增 salamander 混淆（新装默认开、存量升级保持关免重导，可关）与每机随机跳跃端口区间（`HY2_HOP_RANGE=auto`，宽 80）。
* 🧹 **卸载清理补全 + 失败可见**：安装标记、acme.sh/sysctl 快照还原、防火墙回滚校验、三段式卸载报告；部署结尾健康检查；限时订阅到期自动撤回防火墙。
* 🧪 **测试与 CI**：新增 `tests/` 回归测试（89 断言）与 GitHub Actions CI，Release 自动生成 `SHA256SUMS`。


### `v1.0.2` (2026-12-23)
* ✨ **单 Argo 隧道三路径复用**：新增标准 `VMess + WS`（AEAD `alterId: 0`），一条隧道零冗余承载 `VMess / VLESS / Trojan` 三协议；`ECH` 改为可选开关（默认关闭以提升弱网与旧客户端开箱率）。
* 🛡️ **重构默认方案与双 YAML 兼容订阅体系**：默认方案 A 升级为纯 TCP 高稳组合（Hysteria2 降级为可选加速项）；新增现代新协议内核版本提醒，并同步输出自动剔除 AnyTLS/Mieru/Sudoku/ECH 的 **`clash-legacy.yaml`**，全面兼容旧版安卓 Clash Meta（AnyTLS 同步精简字段，规避移动端断流问题）。
* 🧬 **默认反指纹与安全交付升级**：新增**单机动态随机 AnyTLS `padding_scheme`**；剔除 SNI 内置库中的高频公共靶点；支持标准 TCP **`443`** 空闲检测与优先分配；内置纯 Python 终端二维码（**`nyx qr`**），免明文 HTTP 订阅即可安全扫码导入。
* 🎨 **TUI 运维面板与仓库文档视觉升级**：全新暗夜紫终端主题、顶部实时状态概览卡片与三组无右边框菜单；README 新增 Mermaid 架构图、原生 Callout 提示框、协议×客户端兼容矩阵与折叠收纳。

<details>
<summary>📜 展开查看历史版本记录 (v1.0.0 – v1.0.1)</summary>

### `v1.0.1` (2026-12-22)
* 🐛 **适配 Sing-box 1.12.0+ 新版规范**：将已废弃的出站 `domain_strategy` 迁移至官方标准 `dns` (`local`) + `domain_resolver` + `route.default_domain_resolver`。
* 🛡️ **增强出站切换安全性**：`nyx outbound` 同步升级为 `domain_resolver` 写法，并在写入后新增 `sing-box check` 语法预检与失败自动回滚保护。
* 📝 **文档与交互文案规范化**：统一脚本提示与 README 说明，全面面向普通 Linux VPS 与 NAT VPS 场景。

### `v1.0.0` (2026-12-21)
* 🎉 **Nyx 首个正式发布版**：完成模块化架构重构与 `nyx` 全链路命名空间统一。
* ✨ 新增 4 套场景化协议组合 + 10 协议自由多选部署向导与自主 SNI 优选引擎。
* ✨ 新增语义化版本管理（`nyx version`）、安全自更新机制（`nyx self-update`）及防火墙台账回滚。

</details>

---

## ⚠️ 免责声明

本项目仅供网络运维技术研究、Linux 系统调优与代理协议学习使用。请严格遵守所在国家及地区的法律法规，切勿用于任何违法或危害网络安全的用途。
