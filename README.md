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

**面向普通 Linux VPS 的零域名友好、纯单核极简、默认反指纹、主流客户端兼容的代理部署与运维套件**

[![Version](https://img.shields.io/badge/Version-v1.2.0-7c3aed?style=flat-square)](https://github.com/zwaxdapkun/Nyx/releases)
[![Core](https://img.shields.io/badge/Core-Sing--box%201.12%2B%20%7C%20Argo-0ea5e9?style=flat-square)](https://github.com/SagerNet/sing-box)
[![Platform](https://img.shields.io/badge/OS-Debian%20%7C%20Ubuntu%20%7C%20CentOS%20%7C%20Alpine-10b981?style=flat-square)](#)
[![Arch](https://img.shields.io/badge/Arch-amd64%20%7C%20arm64%20%7C%20armv7%20%7C%20386-f59e0b?style=flat-square)](#)

[快速开始](#-快速开始) · [系统架构](#-系统架构) · [协议与客户端兼容](#-协议与客户端兼容矩阵) · [运维面板与命令](#-运维命令与管理面板) · [常见问题](#-常见问题-qa) · [更新日志](#-版本迭代记录) · [English Version](README.en.md)

</div>

---

## ✨ 为什么选择 Nyx？

常规代理部署工具往往走向两个极端：要么将十余种协议一股脑塞进服务器导致端口暴露面大、卸载残留多，要么强绑定域名与复杂反代架构而抬高使用门槛。

**Nyx** 专为 **常规 VPS、普通 Linux VPS 与 NAT 小鸡** 设计，坚守 **纯单核极简、按需组装、默认反指纹、新老客户端兼容与可验证回滚** 五大工程准则：

* 🧩 **零域名开箱 + 有域名平滑进阶**：无需域名即可跑通纯 TCP 高稳直连与 Argo 三路径兜底；拥有自有域名时可无缝启用 ACME 正式证书与固定 Argo 隧道，无需更换整套架构。
* 🧬 **默认反静态指纹加固**：摒弃“千机一面”的默认模板——每台服务器独立生成离散随机端口、随机凭证、随机隧道路径与**单机动态随机 AnyTLS 填充策略 (`padding_scheme`)**；自动剔除高频公共靶点 SNI，并在标准 `443` 端口空闲时优先提示复用。
* 🕵️ **内置 SNI 优选**：零外部脚本依赖，集成全球 30 独立大站并发测速、本机 `/24` 同网段冷门邻居扫描与自定义域名 4 重体检（TLS 1.3 / ALPN `h2` / `X25519` / 证书合规），支持不改端口与密钥的**无损热更换**。
* 📱 **双 YAML 兼容订阅 + 终端安全扫码**：同步输出 **`clash.yaml`**（现代全功能版）与 **`clash-legacy.yaml`**（自动剔除 AnyTLS/Mieru/Sudoku/ECH，解决旧版安卓 Clash Meta 导入即整份报错的痛点）；内置纯 Python 终端二维码（`nyx qr`），无需公网明文 HTTP 订阅即可直接扫码导入。
* 🧹 **按需模块化与可验证卸载**：未勾选的协议不下载二进制、不放行端口、不拉起进程；原生适配 Sing-box 1.12+ 规范，全组件托管至 `systemd` 开机自启，卸载时按台账撤回防火墙与端口跳跃规则并逐条校验，输出三段式清理报告（已清理 / 保留项及原因 / 清理失败）。
* 🌐 **WARP 路由解锁（可选，默认关）**：指定域名（流媒体/AI 服务等，清单可自定义）经 Cloudflare WARP 出站，其余流量直连；注册失败自动降级全直连，不影响节点可用性。
* 🎭 **Reality 自有域名伪装（可选，默认关）**：有自有域名并解析到本机时，Reality 伪装目标可指向本机真实站点（自己的域名、证书与页面，SNI/证书/IP 自洽）；向导与一行流各提示一次，`REALITY_DOMAIN=node.example.com` 预设直接启用，DNS/证书/站点任一步失败自动回退借用 SNI，不阻断部署。本机静态站 ALPN 为 `http/1.1`（无 h2），浏览器直访需 Reality 占 443。
* 🧭 **NaiveProxy 异构备份（可选，默认关）**：纳入 Naive 的意图一句话——为已有自有域名的用户多一条与 Reality 异构的备份路径，复用已有域名与证书基础设施，可选默认关，无域名用户零负担。启用代价与客户端限制见下方「NaiveProxy」一节，启用前请先看。
* 🛟 **出口救援 `nyx save-ip`**：出口 IP 定位异常（被判为中国大陆）时，一键切换 WARP 全局出站，`nyx save-ip --off` 恢复原策略。只改出站、不解决入站被墙；免费 WARP 路由下延迟可能上升数倍，属应急手段；验证失败自动回滚，不留坏配置。
* 🔒 **IP 证书加密订阅（可选，默认关）**：无域名也可为订阅启用 HTTPS（Let's Encrypt 短效 IP 证书，160 小时自动续期）；签发失败降级明文 HTTP 并强警告，节点不受影响。
* 💾 **备份与审计**：`nyx backup` / `nyx restore` 打包恢复配置；防火墙变更记入 `/etc/nyx/audit.log`；服务异常退出自动拉起（`Restart=on-failure`）。

---

## 🏗️ 系统架构

```mermaid
flowchart LR
    Client["客户端<br/>(Clash Verge Rev / Karing / Shadowrocket / FlClash)"]

    subgraph Direct["直连 TCP 抗封锁通道"]
        RV["VLESS-Reality-Vision<br/>(优先 443 / 随机端口)"]
        AT["AnyTLS (可选)<br/>(单机随机 Padding)"]
    end

    subgraph Argo["单 Argo 隧道三路径复用"]
        CF["Cloudflare 边缘 / 优选域名"]
        AR["nyx-argo-router<br/>(本机路径分流器)"]
        VM["VMess-WS (兼容性最好)"]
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
> 常规 VPS 与一般跨境线路建议直接按回车选择默认的 **方案 A（VLESS-Reality-Vision + Argo 三路径：VMess / VLESS / Trojan）**，纯 TCP 高稳，适合多数主流客户端（旧版安卓 Clash Meta 请用 `clash-legacy.yaml`）。

### 2. 无交互极客一行流（支持自动优选 SNI 与 优先 443）

```bash
AUTO_MODE=1 PROTOCOLS="A" SNI="auto" PREFER_443=1 bash <(curl -fsSL https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh)
```

> [!WARNING]
> 为避免配置参数经明文 HTTP 长期暴露在公网，建议优先在 SSH 终端运行 **`nyx qr`** 直接扫码导入单节点；若使用在线订阅导入，导入完毕后请立即执行 **`nyx sub-off`** 关闭订阅端口。

> [!IMPORTANT]
> **手动校验下载（可选但推荐）**：从 GitHub Release 下载 `nyx.sh` 与 `SHA256SUMS` 到同一目录后运行 `sha256sum -c SHA256SUMS`，两行均显示 `OK` 再执行。`nyx self-update` 已自动做同样的校验。

---

## 📦 预设方案与协议矩阵

### 场景化快捷方案

| 方案 | 组合定位 | 包含协议 | 推荐人群与特点 |
| :---: | :--- | :--- | :--- |
| **A** *(默认)* | **纯 TCP 高稳** | `VLESS-Reality-Vision` + `Argo 三路径 (VMess/VLESS/Trojan)` | 无 UDP 波动，适合多数主流客户端 |
| **B** | **现代双 TCP 抗特征** | `VLESS-Reality-Vision` + `AnyTLS` + `Argo 三路径` | 增加第二条随机填充 TCP 备线，附带老版兼容订阅 |
| **C** | **极简直连 + 可选加速** | `VLESS-Reality-Vision` + `AnyTLS` + `Hysteria2` | 适合对 UDP 较友好的线路，Hysteria2 作为可选加速 |
| **D** | **自定义按需多选** | 10 种协议自由勾选 | 进阶按需组装，绝不安装未勾选组件 |

### 协议 × 客户端兼容矩阵

下表表示协议与客户端的字段支持关系，不代表每个客户端版本、每种网络环境都已实测可用。实际连接还受客户端核心版本、DNS 策略、UDP 处理和线路路径影响。

| 协议组合 | 传输层 | Clash Verge Rev / FlClash | 安卓 Clash Meta (CMFA) | Shadowrocket (iOS) | v2rayN / v2rayNG | 备注 |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **VLESS-Reality-Vision** | TCP | ✅ | ⚠️ 支持协议；有限测试曾出现直连超时 | ✅ | ✅ | 日常主力直连，免证书 |
| **Argo: VMess-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | 兜底路径，AEAD (`alterId: 0`) |
| **Argo: VLESS-WS / Trojan-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | 与 VMess 共用单隧道，零额外开销 |
| **AnyTLS** | TCP | ✅ | ⚠️ 需 `v2.11+`；有限测试曾出现直连超时 | ⚠️ 需 `v2.2.80+` | ⚠️ 需 sing-box 内核 | 单机动态随机 Padding；旧版 CMFA 请用兼容订阅 |
| **Hysteria2 / TUIC v5** | QUIC/UDP | ✅ | ⚠️ 支持协议；结果受版本与网络影响 | ✅ | ✅ | 可选 UDP 加速，受部分移动网络策略影响 |
| **NaiveProxy**（可选） | TCP (HTTP/2 over TLS) | ⚠️ 需 Mihomo 内核 `v1.19.36+`，Verge 当前捆绑内核不支持 | ⚠️ 同左，FlClash 官方版未提支持 | ✅ 需 `v2.2.79+` | ⚠️ 需 sing-box 内核 | 必须自有域名；不进主订阅，见下节 |
| **Snell v4 / Mieru / Sudoku** | TCP | ✅ (Mihomo) | ⚠️ 部分支持 | ⚠️ 仅 Snell | ❌ | 独立按需进程，面向进阶场景 |

### 客户端选择提示（有限测试）

以下是基于 2026-12-24 至 2026-12-25 有限实测的提示建议，不是兼容保证：

- **iOS**：可优先尝试 Shadowrocket 或 Karing。
- **Android**：可优先尝试 Karing；FlClash 可作备选。已有测试中，FlClash 的结果随 VPS 和节点类型不同而变化，遇到直连超时可换客户端复测。
- **PC**：可优先尝试 Clash Verge Rev；Karing、FlClash 可作备选。
- **CMFA**：在 2026-12-24 的有限测试中出现直连超时，因此暂不列为首选；这不代表所有版本和网络环境均不可用。旧版导入问题仍按下方 `clash-legacy.yaml` 说明处理。

Karing 使用 sing-box 相关核心，Nyx 服务端也使用 sing-box；这可能减少跨实现差异，但只是机制解释，不能证明所有版本和网络都可用。获取 Karing 请只用官方渠道：[karing.app](https://karing.app)、[GitHub KaringX/karing](https://github.com/KaringX/karing)，或在 App Store 搜索 `karing vpn`；Android 请从官网或 GitHub 下载，避免仿冒来源。

> [!IMPORTANT]
> 选择 **方案 B** 或自定义勾选 `AnyTLS` / `Mieru` / `Sudoku` 时，Nyx 会并行输出 **`clash.yaml`**（现代全功能版）与 **`clash-legacy.yaml`**（自动过滤新协议与 ECH 字段）。使用旧版安卓 Clash Meta（`v2.8–v2.10`）请直接导入 `clash-legacy.yaml`，避免因不识别新字段导致整份订阅加载失败。

### NaiveProxy（可选，默认关）：意图、代价与订阅路径

**意图一句话**：为已有自有域名的用户多一条与 Reality 异构的备份路径，
复用已有域名与证书基础设施，可选默认关，无域名用户零负担。
它不替代 Reality 默认路径，也不进方案 A/B/C；向导中为 11 号协议，
一行流用 `NAIVE=1` 叠加任意方案，`NAIVE=0` 强制关闭。

**启用代价（启用前先确认）**：
- 必须有自有域名并解析到本机（仅 DNS，不要开 CDN 代理），且需要
  正式证书——客户端无法跳过证书校验，自签节点不可用。域名默认沿用
  `REALITY_DOMAIN` 并共用其证书，也可独立设置
  `NAIVE_DOMAIN=node.example.com`；无域名、DNS 不符或证书失败时只
  跳过 Naive 并明示原因，其余协议照常部署（Naive 为唯一协议时
  提前硬报错，不产生空部署）。
- 走随机高位 TCP 端口与 Reality 443 共存（`NAIVE_PORT` 可指定，
  拒绝 80/443）；UDP 经 UoT 转发，不承诺游戏级 UDP 表现。

**客户端支持（明示）**：
- ✅ 支持：Shadowrocket `v2.2.79+`；Mihomo 内核 `v1.19.36+`。
- ❌ 不支持：Clash Verge Rev 当前捆绑内核（导入含 Naive 的订阅会
  整份校验失败，需等其升级内核）；FlClash 官方版未提 Naive 支持；
  Surge 不支持。

**三条订阅路径**：
1. 主订阅 `clash.yaml` **不含 Naive**，启用前后逐字节不变，现有
   客户端（含 Clash Verge Rev）零影响；`clash-legacy.yaml` 同样不含。
2. 独立订阅 `clash-naive.yaml` 含全部节点（含 Naive），仅供
   Mihomo `v1.19.36+` 等支持 naive 的内核导入，旧内核导入会整份
   校验失败。
3. 链接订阅（`nodes.txt` / `sub.txt`）含 Naive 分享链接，其中
   `http2://` 为 Shadowrocket 原生格式（带 padding 与 UoT，界面
   类型显示 HTTP2、名称 `Nyx-Naive`），`naive+https://` 为通用
   格式；Shadowrocket 用链接订阅更新即可随订阅拿到 Naive。

---

## 🛠️ 运维命令与管理面板

安装完成后，全局命令 `nyx` 自动注册至 `/usr/local/bin/nyx`。终端输入 `nyx` 即可呼出带顶部实时状态概览卡片的暗夜紫分组中文面板：

```text
nyx                # 呼出分组式中文运维面板 (顶部为 VPS 与运行状态, IP 已遮蔽)
nyx qr             # 生成单节点终端二维码 (纯 Python 零依赖，免明文 HTTP 安全扫码)
nyx info           # 查看所有单节点链接、现代版与老客户端兼容版订阅地址
nyx status         # 查看 Systemd 服务状态、已放行端口与端口跳跃规则
nyx doctor         # 只读诊断配置、服务、监听、DNS 与资源（输出遮蔽敏感信息）
nyx doctor --sni   # 同上，并复检当前 Reality SNI 的外部 TLS 目标
nyx sni            # 启动 SNI 优选并热更换 Reality 伪装域名 (双 YAML 联动)
nyx sub-on [分钟]  # 临时开启订阅服务 (默认 15 分钟后自动关闭)
nyx sub-off        # 立即关闭订阅服务并撤回订阅端口防火墙规则
nyx restart        # 重启所有已启用的 Nyx 服务
nyx update         # 更新核心至 Nyx 锁定的已校验版本 (sha256 校验, 失败自动回滚)
nyx self-update    # 从 GitHub Release 自更新 (SHA256SUMS 校验, 拒绝降级)
nyx save-ip        # 出口 IP 定位异常时切换 WARP 全局出站 (--off 恢复原策略)
nyx outbound       # 一键切换出站优先级 (IPv4优先 / IPv6优先 / 仅IPv4，含校验回滚)
nyx version        # 查看 Nyx 脚本版本、配置版本与核心组件版本
nyx install        # 重新选择协议组合 (默认保留原端口与密钥)
nyx backup [路径]  # 打包备份 /etc/nyx 配置与 info.txt (含凭证, 权限 600)
nyx restore <文件> # 从备份包恢复配置 (校验完整性, 不自动重启)
nyx restore --check <文件> # 只读验包: 完整性/路径/版本与时间, 不改配置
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
| `WARP_UNLOCK` | `1` / `0` | `0` | WARP 路由解锁开关（指定域名走 WARP，其余直连；失败降级直连） |
| `WARP_UNLOCK_DOMAINS` | `netflix.com,openai.com` | 内置清单 | 逗号分隔的域名后缀，整表覆盖基础清单 |
| `WARP_EXTRA_DOMAINS` | `example.com,foo.bar` | 空（沿用已保存） | 在基础清单外追加走 WARP 的域名后缀；`none` 清空，持久保存 |
| `WARP_DIRECT_DOMAINS` | `example.com` | 空（沿用已保存） | 直连例外域名后缀，优先级最高；`none` 清空，持久保存 |
| `SUB_HTTPS` | `1` / `0` | `0` | IP 证书加密订阅开关（需 80 端口可达；失败降级 HTTP 并警告） |
| `SUB_PORT` | `8443` 等端口号 | 空（随机分配，沿用已保存） | 指定订阅端口，与 `SUB_HTTPS` 可组合；与 Reality 443 等已占用端口冲突时明确报错中止，不自动换端口。NAT 模式与 `NAT_SUB_PORT` 同义，双设须一致 |
| `REALITY_DOMAIN` | `node.example.com` / `none` | 空（关） | Reality 自有域名伪装：域名须已解析到本机（仅 DNS，不要开 CDN 代理），证书与本机静态站全自动；任一步失败回退借用 SNI，`none` 关闭 |
| `NAIVE` | `1` / `0` | 空（由协议选择决定） | NaiveProxy 开关：`1` 强制启用（可叠加方案 A/B/C），`0` 强制关闭；必须有自有域名，见上节 |
| `NAIVE_DOMAIN` | `node.example.com` / `none` | 空（沿用已保存或 `REALITY_DOMAIN`） | NaiveProxy 域名，须已解析到本机；`none` 明确不用 |
| `NAIVE_PORT` | `23456` 等端口号 | 空（随机高位，沿用已保存） | NaiveProxy 指定端口，拒绝 80/443，与已占用端口冲突时部署前报错 |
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
* 漏洞报告见 [SECURITY.md](SECURITY.md)；完整变更见 [CHANGELOG.md](CHANGELOG.md)；旧版本升级见 [UPGRADE.md](UPGRADE.md)。

---

## ❓ 常见问题 Q&A

<details>
<summary><b>入门与选择</b></summary>

### 没有域名能用吗？
能。默认方案 A（Reality + Argo 三路径）零域名开箱。有域名可进阶启用
ACME 正式证书与固定 Argo 隧道，不用换架构。

### 方案 A/B/C/D 怎么选？
- A（默认）：Reality + Argo 三路径，纯 TCP，兼容性最好，适合大多数线路。
- B：A + AnyTLS，多一条随机填充 TCP 备线，适合想加强抗特征的用户。
- C：Reality + AnyTLS + Hysteria2，无 Argo，适合 UDP 友好的线路。
- D：10 协议自定义，适合明确知道自己要什么的进阶用户。

### 支持哪些系统和架构？
Debian / Ubuntu / CentOS / Alpine，amd64 / arm64 / armv7 / 386。
注意 Mieru、Sudoku 上游仅提供 amd64/arm64 资产，其他架构选择它们会
明确报错，不会安装未校验文件。

### NAT 小鸡能用吗？
能。直连协议需要转发端口与部署端口一致；Argo 路径不依赖入站端口，
可作兜底。Hysteria2 跳跃区间在 NAT 机上通常不可用，建议关闭跳跃。

</details>

<details>
<summary><b>客户端与订阅</b></summary>

### 安卓直连节点超时，Argo 节点却能连？
先在 VPS 上运行 `nyx doctor`，确认服务端配置、服务、监听端口和 DNS 体检没有明确失败；再换推荐客户端复测，Android 可优先尝试 Karing，FlClash 可作备选。若换客户端后恢复，问题更可能在原客户端版本、核心或其 DNS/路由设置；若多个客户端都超时，再查云安全组、端口放行和线路路径。单次超时不能直接定性为某一方的问题。

### TUIC 显示“失败”，和 Reality / AnyTLS 显示“超时”是一回事吗？
不要混为一类。TUIC 走 QUIC/UDP，显示失败时先查 UDP 端口与云安全组、客户端 TUIC 支持和网络对 UDP 的处理；Reality / AnyTLS 是 TCP 直连，超时更常涉及 TCP 路径、客户端核心或 DNS/路由设置。先运行 `nyx doctor` 看服务端状态，再分别用推荐客户端复测。

### 旧版安卓 Clash Meta 导入报错？
用 `clash-legacy.yaml` 订阅。Nyx 会同步输出现代版与老客户端兼容版，
兼容版自动剔除 AnyTLS/Mieru/Sudoku/ECH 等旧内核不识别的字段，
避免整份订阅加载失败。

### 节点不全 / 订阅拉不到节点？
先分清是订阅没拉到还是节点被过滤：Nyx 按路径分发固定订阅文件，
不按客户端 UA 返回不同内容。旧内核不识别新协议字段时，整份订阅
可能校验失败（表现为拉不到或节点不全）——旧版安卓 Clash Meta 用
`clash-legacy.yaml`；启用 Naive 后 Clash Verge Rev 请继续用主订阅
`clash.yaml`（不含 Naive），不要导入 `clash-naive.yaml`。
Shadowrocket 看不到 Naive 时，确认用的是链接订阅
（`nodes.txt` / `sub.txt`）而非 Clash YAML 订阅。

### NaiveProxy 是什么？开不开？
可选异构备份，默认关。为已有自有域名的用户多一条与 Reality
异构的备份路径，复用已有域名与证书基础设施，无域名用户零负担。
代价：必须自有域名加正式证书、随机高位端口、UDP 经 UoT；
客户端仅 Shadowrocket `v2.2.79+` 与 Mihomo 内核 `v1.19.36+`
支持，Clash Verge Rev 当前内核、FlClash 官方版、Surge 不支持。
没有域名或客户端不支持就不要开，默认路径不受影响。
详见上方「NaiveProxy」一节。

### 订阅链接是明文 HTTP，安全吗？
订阅路径含 32 位随机 Token，默认限时 15 分钟自动关闭并撤回防火墙
放行。更推荐 `nyx qr` 终端扫码导入单节点，不经公网传输；
用在线订阅导入后请立即 `nyx sub-off`。

### 节点链接里的优选域名是什么？
Argo 节点除隧道域名外还附带若干 Cloudflare 优选域名入口，作用是
绕开隧道域名本身的 DNS 污染/劣化。流量仍经你的隧道，优选域名只作
连接入口。介意第三方域名可只用隧道域名节点，删除优选节点即可。

### 为什么 Argo 节点过段时间连不上了？
临时隧道域名在 cloudflared 重启后会变化，旧订阅里的 Argo 节点随之
失效。重新部署或更新订阅即可；想长期稳定请绑定自有域名用固定隧道。

</details>

<details>
<summary><b>升级与运维</b></summary>

### 如何从旧版本升级？
见 [UPGRADE.md](UPGRADE.md)。要点：备份 → 下载新版脚本并校验
SHA256SUMS → 替换 → 同方案 `nyx install` 保留端口与密钥。
v1.0.3 之后可直接 `nyx self-update`。

### 重装会丢端口和密钥吗？
默认保留（`KEEP_CREDS=1`），客户端直连配置无需重新导入。
Argo 临时隧道域名会变，需更新一次订阅。想轮换凭证时在向导选不保留。

### 服务显示 active 但代理连不上？
先运行 `nyx doctor` 做只读诊断，再用 `nyx status` 确认服务与端口。
若 doctor 没有明确失败，先换推荐客户端复测；仍不通再查云安全组、
端口放行与 `journalctl -u nyx-singbox -n 30 --no-pager`，最后才考虑
按升级指南同方案重装刷新配置与隧道。

### `nyx update` 和 `nyx self-update` 有什么区别？
`update` 更新核心组件（sing-box/cloudflared）到 Nyx 锁定的已校验
版本，失败自动回滚；`self-update` 更新 Nyx 脚本本身，走 GitHub
Release 并校验 SHA256SUMS，拒绝降级。

### 为什么组件不是最新版？
Nyx 锁定具体版本并内置 sha256 校验，优先保证可验证与兼容，
不追踪 latest。组件升级随 Nyx 版本发布，变更见 CHANGELOG。

### WARP 解锁是什么？开不开？
可选功能，默认关。开启后清单内域名（Netflix、Disney+、OpenAI 等，
可用 `WARP_UNLOCK_DOMAINS` 自定义）经 Cloudflare WARP 出站，
其余流量仍从 VPS 直连。适合 VPS 出口 IP 被流媒体/AI 服务限制的场景；
不需要就保持关闭。WARP 注册失败时自动降级全直连，节点照常可用。

### 如何给 WARP 追加域名或设置直连例外？
部署时设置环境变量即可，之后重装自动沿用：
`WARP_EXTRA_DOMAINS="example.com,foo.bar"` 在基础清单外追加走 WARP
的域名后缀；`WARP_DIRECT_DOMAINS="example.com"` 设置直连例外，
优先级最高，高于基础与追加清单。用 `WARP_UNLOCK_DOMAINS` 整表覆盖
基础清单时，追加与直连例外仍然叠加生效。清空已保存清单用
`WARP_EXTRA_DOMAINS=none` 或 `WARP_DIRECT_DOMAINS=none` 后重跑部署。
非法域名项会被提示并跳过；`nyx status` 与 `nyx doctor` 只显示
基础/追加/例外数量，不打印完整自定义清单。

### 节点异常时先查什么？
先在 VPS 上运行 `nyx doctor`：只读检查配置、服务、监听、DNS、
系统时间同步与资源，输出遮蔽敏感信息。doctor 有明确失败时按其
下一步提示处理；没有明确失败时，再换推荐客户端复测，并查云安全组
与端口放行。单次超时不能直接定性为某一方的问题。

### IP 证书加密订阅是什么？和域名证书有什么区别？
无域名时也能给订阅链接启用 HTTPS：Nyx 用 Let's Encrypt 短效 IP 证书
（有效期 160 小时，自动续期）为订阅服务提供 TLS。需要 80 端口可达
完成验证，NAT 机通常不可用、会自动跳过。签发或续期失败时降级为
明文 HTTP 并给出警告，节点本身不受影响；仍建议导入后 `nyx sub-off`。

### 如何备份和迁移到新 VPS？
`nyx backup` 把 `/etc/nyx` 配置与 info.txt 打包（默认存 /root，
含凭证、权限 600，请妥善保管）。新机装好 Nyx 后 `nyx restore <备份包>`
恢复配置，再同方案 `nyx install` 保留端口密钥部署即可。

### /24 邻居扫描有什么风险？
SNI 优选中的 `/24` 同网段扫描会向邻居 IP 发起连接探测，
可能触发云厂商滥用投诉。默认不扫描；向导中选中时会二次确认，
不确定就不要开启，用内置大站测速或自定义域名即可。

</details>

<details>
<summary><b>自有域名伪装与出口救援</b></summary>

### Reality 自有域名伪装是什么？不开行吗？
可选功能，默认关，不开就是原来的借用 SNI 模式，默认路径不变。
有自有域名时，先把子域名 A 记录解析到本机（仅 DNS，不要开 CDN
代理），部署时在提示处选择启用，或预设
`REALITY_DOMAIN=node.example.com`。证书签发、本机静态站与 Reality
配置全自动；DNS 未生效、证书失败等任一步出问题，自动回退借用
SNI 并明示原因，节点照常部署。关闭用 `REALITY_DOMAIN=none` 重跑。
已知边界：本机静态站 ALPN 为 `http/1.1`（无 h2）；浏览器直访域名
需要 Reality 占用 443，非 443 时伪装成立、直访不通属预期。

### 出口 IP 被判为中国大陆（送中）怎么办？
运行 `nyx save-ip`：诊断当前出口定位后切换 WARP 全局出站并验证
新出口，`nyx save-ip --off` 恢复原出站策略（直连或原 WARP 分流）。
只改出站，不解决入站被墙；WARP 出口也可能被判中国大陆或被部分
服务拒绝，免费 WARP 路由下延迟可能上升数倍，属应急手段、非保证。
验证失败会自动回滚到操作前配置，节点保持可用。

### 订阅端口能指定吗？能和 HTTPS 同时用吗？
能。`SUB_PORT=8443` 指定订阅端口，与 `SUB_HTTPS=1` 可组合为
HTTPS + 指定端口。与 Reality 443 等已占用端口冲突时明确报错中止、
不自动换端口，且在改动现有节点前校验。未设时随机分配、重装沿用
已保存端口。NAT 模式下 `NAT_SUB_PORT` 与 `SUB_PORT` 同义，
双设须一致。

</details>

<details>
<summary><b>Hysteria2</b></summary>

### Hysteria2 节点连不上，先查什么？
先在 VPS 上运行 `nyx doctor`，看 Hy2 服务、UDP 监听、跳跃区间与混淆配置是否一致；再确认云安全组已放行 Hy2 端口（启用跳跃时还要放行整个区间），并确认客户端已重新导入开启混淆后的节点。doctor 只读检查，不会修改配置或重启服务。

### 混淆（salamander）开不开？
全新安装默认开，抗特征更强；v1.0.2 及以前存量升级默认保持关，
旧客户端免重导。开启后 Hy2 节点需重新导入；极旧客户端不支持混淆
时可在向导关闭。

### 端口跳跃有什么用？为什么默认关？
跳跃让客户端在一段 UDP 区间内轮换端口，抗 QoS/封锁。
默认关是因为云安全组未放行区间时客户端会连不上；
开启选 `auto` 每机随机生成宽 80 区间，记得同步放行安全组。

</details>

<details>
<summary><b>卸载与安全</b></summary>

### 卸载会清掉什么？保留什么？
按安装标记清理：服务、防火墙规则（逐条校验）、acme.sh（Nyx 安装的）、
sysctl 参数按快照还原、Nyx 目录。保留并在报告明示：系统依赖包、
云安全组规则、journal 日志、客户端已导入配置。

### 以 root 运行安全吗？
任何 root 脚本都应先审查再运行。Nyx 的措施：组件版本锁定 + sha256
校验、无 `curl | sh`、自更新只走 Release 校验、凭证文件 600 权限。
信任模型详见 SECURITY.md。

### 凭证泄露了怎么办？
重跑 `nyx install` 并选择不保留密钥，全部凭证轮换，旧节点链接作废；
客户端重新导入新订阅。不要把 `nyx info` 输出整段发到公开场合。

</details>

---

## 📋 版本迭代记录

发布节奏：大版本（x.y.0）加功能；小版本（x.y.z）只修严重问题，不加新功能。没有多平台实机抽查不发版。

### `v1.2.0` (2027-01-02)
* 🧭 **NaiveProxy 异构备份（可选，默认关）**：为已有自有域名的用户多一条与 Reality 异构的备份路径，复用已有域名与证书基础设施，无域名用户零负担。TCP-only（HTTP/2 over TLS）随机高位端口与 Reality 443 共存，`NAIVE=1` 叠加任意方案，域名默认沿用 `REALITY_DOMAIN`；无域名/证书失败只跳过本协议并明示。主订阅不含 Naive、现有客户端零影响，独立订阅 `clash-naive.yaml` 供 Mihomo `v1.19.36+`，链接订阅含 Shadowrocket 原生 `http2://`；Clash Verge Rev 当前内核、FlClash 官方版、Surge 不支持，文档明示。
* 🛠️ **sing-box 升至 1.14.13**（官方 digest 四架构哈希锁定），修复 1.14.10 naive padding 吞字节已知问题；部署前端口硬校验、证书三情形与续期共用处理，存量机保留凭证重部署实机验证。

### `v1.1.0` (2027-01-01)
* 🎭 **Reality 自有域名伪装（可选，默认关）**：自有域名解析到本机后，Reality 伪装目标指向本机真实站点，SNI/证书/IP 自洽；向导与一行流各提示一次，`REALITY_DOMAIN` 预设优先，DNS/证书/站点全自动，失败回退借用 SNI。doctor 增加只读检查，卸载全清理。静态站 ALPN 为 `http/1.1`。
* 🛟 **`nyx save-ip` 出口救援**：出口 IP 定位异常（被判为中国大陆）时一键切换 WARP 全局出站，`--off` 恢复原策略；客户端等价验证，失败自动回滚。免费 WARP 下延迟可能上升数倍，属应急手段。
* 🖥️ **界面优化**：面板分组对齐、菜单编号顺排（1–16，卸载在最后）、窄终端单列不乱版，纯展示层。
* 🔌 **方便小项**：`SUB_PORT` 指定订阅端口并与 `SUB_HTTPS` 正交组合，冲突在改动节点前报错；doctor 警告/失败均带下一步建议；面板/info 客户端提示一行（有限测试口径）。
* 🛠️ **WARP endpoint 修复**：注册响应主机名带端口导致 warp-out 连不上，解析与存量配置生成均已清洗，存量账户不用重新注册；瘦身第一批与 shellcheck 增量检查入 CI，默认路径金样不变。

### `v1.0.8` (2026-12-25)
* 🛠️ **自更新原子替换（严重问题修复）**：`nyx self-update` 成功提示后出现函数碎片报错，根因为原地覆盖正在运行的脚本自身。现改为同目录临时文件原子重命名替换，成功后立即退出并提示重新运行 `nyx`；`install_self_cli` 的复制与下载路径一并改为原子替换，并新增模拟自更新替换自身的回归测试。v1.0 冻结后仅修此严重问题，不加新功能。

### `v1.0.7` (2026-12-25)
* 🌐 **WARP 分流可控**：`WARP_EXTRA_DOMAINS` 在内置清单基础上追加走 WARP 的域名，`WARP_DIRECT_DOMAINS` 设置直连例外且优先级最高；两者持久保存、重装沿用，`nyx status` / `nyx doctor` 只显示数量。未设置时路由与 v1.0.6 一致。
* 🩺 **只读诊断补强**：`nyx doctor` 增加系统时间同步检查（未同步警告、不自动改时间）；新增 `nyx restore --check <备份文件>` 只读验包，校验完整性与路径安全性，不改现有配置、不显示备份主机名与凭证。
* 🖥️ **状态可见**：入口面板增加 VPS 状态行（系统/内核/架构/虚拟化/BBR 实际算法、资源、地址族与遮蔽 IP、核心锁定版、服务与 WARP 分流数量），只读本机、不联网；安装结束汇总顶部增加 VPS 快照、核心版本与健康检查结果。
* 🏁 原定 v1.0 系列收官版；后因自更新严重问题发布 v1.0.8 修复。

### `v1.0.6` (2026-12-25)
* 🩺 **`nyx doctor` 只读诊断**：一次检查配置、应运行服务、监听端口、Hy2 一致性、Argo/WARP/IP 证书状态、默认 DNS 体检、地址族、BBR 与资源；不改配置、不重启服务，输出遮蔽敏感信息。`nyx doctor --sni` 额外复检当前 Reality SNI 的外部 TLS 目标。
* 📱 **客户端选择提示**：README / README.en 基于有限实测给出 iOS、Android、PC 的优先尝试顺序与测试边界，补充安卓直连超时、TUIC 失败与 Hy2 不通的通用排查；是提示建议，不作全面兼容保证。
* 📝 **措辞审计扩展**：文档边界与禁用表述断言扩充并接入 CI。
* 🏁 当时计划为 v1.0 系列收官版，后续实际以 v1.0.7 收官。

### `v1.0.5` (2026-12-24)
* 🌍 **英文文档**：新增独立英文版 README.en.md（顶部语言切换），讲清核心特色与主要操作步骤；交互面板仍为中文界面，文档中已注明。
* 🩺 **部署前体检**：安装向导清屏后打印内存/CPU/磁盘/内核一行摘要，低配给出方案建议；只读检测、不阻断部署，`NYX_SKIP_PREFLIGHT=1` 可跳过。
* 🚀 **BBR 支持检测**：调优前检测内核是否支持 BBR，不支持时明示跳过该项、其余调优照常；应用后报告生效或降级，高延迟线路下拥塞控制更稳。
* 🌐 **IPv6 完整性**：纯 IPv6 场景下出站策略自动切到可用地址族并提示，订阅一键导入补 v6 方括号编码，域名证书支持 `--listen-v6`，IP 证书跳过原因区分 NAT 与无 IPv4；双栈行为不变。

### `v1.0.4` (2026-12-24)
* 🌐 **WARP 路由层解锁（默认关）**：指定域名经 Cloudflare WARP 出站、其余流量直连，清单可用 `WARP_UNLOCK_DOMAINS` 自定义；注册失败降级为全直连，部署不中止。
* 🔐 **IP 证书加密订阅（默认关）**：Let's Encrypt 短效 IP 证书（160 小时、自动续期）为订阅提供 HTTPS；签发失败降级为 HTTP 并给出警告，节点不受影响。
* 🧹 **实机问题清零**：修复 `nyx status` 中 inactive 重复打印；部署健康检查只核对本次所选协议，部署时清理未选协议残留（mita 包仅清理带 Nyx 安装标记的）。
* 💾 **运维补强**：新增 `nyx backup` / `nyx restore`、防火墙变更审计日志 `/etc/nyx/audit.log`、服务自动拉起补齐，`nyx status` 增加连接数概览；/24 邻居扫描增加风险警告与二次确认（默认不扫）。
* 📚 **文档与社区**：README 新增折叠式常见问题 Q&A，新增 UPGRADE.md、CONTRIBUTING.md 与 Issue/PR 模板；措辞审计断言接入 CI。

### `v1.0.3` (2026-12-23)
* 🔐 **供应链校验**：全部组件版本锁定 + sha256 校验下载，`nyx update` 先校验后替换带回滚，`nyx self-update` 改走 Release + SHA256SUMS 并拒绝降级；告别追踪 latest 与 `curl | sh`。
* 🛡️ **Hysteria2 补强**：新增 salamander 混淆（新装默认开、存量升级保持关免重导，可关）与每机随机跳跃端口区间（`HY2_HOP_RANGE=auto`，宽 80）。
* 🧹 **卸载清理补全 + 失败可见**：安装标记、acme.sh/sysctl 快照还原、防火墙回滚校验、三段式卸载报告；部署结尾健康检查；限时订阅到期自动撤回防火墙。
* 🧪 **测试与 CI**：新增 `tests/` 回归测试（89 断言）与 GitHub Actions CI，Release 自动生成 `SHA256SUMS`。


### `v1.0.2` (2026-12-23)
* ✨ **单 Argo 隧道三路径复用**：新增标准 `VMess + WS`（AEAD `alterId: 0`），一条隧道零冗余承载 `VMess / VLESS / Trojan` 三协议；`ECH` 改为可选开关（默认关闭以提升弱网与旧客户端开箱率）。
* 🛡️ **重构默认方案与双 YAML 兼容订阅体系**：默认方案 A 升级为纯 TCP 高稳组合（Hysteria2 降级为可选加速项）；新增现代新协议内核版本提醒，并同步输出自动剔除 AnyTLS/Mieru/Sudoku/ECH 的 **`clash-legacy.yaml`**，兼容旧版安卓 Clash Meta（AnyTLS 同步精简字段，规避移动端断流问题）。
* 🧬 **默认反指纹与安全交付升级**：新增**单机动态随机 AnyTLS `padding_scheme`**；剔除 SNI 内置库中的高频公共靶点；支持标准 TCP **`443`** 空闲检测与优先分配；内置纯 Python 终端二维码（**`nyx qr`**），免明文 HTTP 订阅即可安全扫码导入。
* 🎨 **TUI 运维面板与仓库文档视觉升级**：暗夜紫终端主题、顶部实时状态概览卡片与三组无右边框菜单；README 新增 Mermaid 架构图、原生 Callout 提示框、协议×客户端兼容矩阵与折叠收纳。

<details>
<summary>📜 展开查看历史版本记录 (v1.0.0 – v1.0.1)</summary>

### `v1.0.1` (2026-12-22)
* 🐛 **适配 Sing-box 1.12.0+ 新版规范**：将已废弃的出站 `domain_strategy` 迁移至官方标准 `dns` (`local`) + `domain_resolver` + `route.default_domain_resolver`。
* 🛡️ **增强出站切换安全性**：`nyx outbound` 同步升级为 `domain_resolver` 写法，并在写入后新增 `sing-box check` 语法预检与失败自动回滚保护。
* 📝 **文档与交互文案规范化**：统一脚本提示与 README 说明，全面面向普通 Linux VPS 与 NAT VPS 场景。

### `v1.0.0` (2026-12-21)
* 🎉 **Nyx 首个正式发布版**：完成模块化架构重构与 `nyx` 全链路命名空间统一。
* ✨ 新增 4 套场景化协议组合 + 10 协议自由多选部署向导与SNI 优选。
* ✨ 新增语义化版本管理（`nyx version`）、安全自更新机制（`nyx self-update`）及防火墙台账回滚。

</details>

---

## ⚠️ 免责声明

本项目仅供网络运维技术研究、Linux 系统调优与代理协议学习使用。请严格遵守所在国家及地区的法律法规，切勿用于任何违法或危害网络安全的用途。
