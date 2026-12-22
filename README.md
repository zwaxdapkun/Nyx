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

**轻量克制、按需组装、高隐蔽性的现代 Linux VPS 代理部署与运维套件**

[![Version](https://img.shields.io/badge/Version-v1.0.1-7c3aed?style=flat-square)](https://github.com/YOUR_GITHUB_USER/Nyx/releases)
[![Core](https://img.shields.io/badge/Core-Sing--box%201.12%2B%20%7C%20Argo-0ea5e9?style=flat-square)](https://github.com/SagerNet/sing-box)
[![Platform](https://img.shields.io/badge/OS-Debian%20%7C%20Ubuntu%20%7C%20CentOS%20%7C%20Alpine-10b981?style=flat-square)](#)
[![Arch](https://img.shields.io/badge/Arch-amd64%20%7C%20arm64%20%7C%20armv7%20%7C%20386-f59e0b?style=flat-square)](#)

</div>

---

## ✨ 为什么选择 Nyx？

市面上的“全家桶”脚本往往把十几种协议一股脑塞进服务器，不仅占用内存、拉满暴露面，还常伴随明文长期暴露订阅、重启掉线和卸载残留防火墙规则等问题。

**Nyx** 专为 **常规跨境线路的普通 Linux VPS** 与 **NAT 小鸡** 深度设计，坚持**按需安装、安全隔离、开机自启、无痕回滚**四大工程原则：

* 🧩 **真正模块化按需部署**：提供 4 套场景化预设方案 + 10 种主流/前沿协议自由勾选。**未勾选的协议不下载二进制、不放行端口、不拉起进程**。
* 🕵️ **内置自主 SNI 智能优选与热更换引擎**：无需依赖外部脚本，一键实现**全球 30 大厂并发测速**、**本机 `/24` 同网段隐蔽邻居扫描**与**自定义域名 4 重体检**（TLS 1.3 / ALPN `h2` / `X25519` / 证书合规），并支持不改端口与密钥的**无损热更换 Reality SNI**。
* 🔐 **生产级安全设计**：每条协议独立随机凭证与离散随机端口；支持自签证书与 `acme.sh` Let's Encrypt 正式证书双模式；订阅服务禁止目录遍历，默认 **15 分钟自动关闭并撤回防火墙规则**。
* 🚀 **常规跨境线路深度调优**：自动启用 BBR + FQ、按物理内存自适应读写缓冲（常规 VPS 自动启用 32MB 大窗口）、开启 `tcp_mtu_probing` 抗 MTU 黑洞；支持 **Hysteria2 UDP 端口跳跃**抗晚高峰限速；生成的 Mihomo/Clash 配置内置 **DoH + ECH + 自动测速 + 国内直连分流**。
* ⚙️ **长效运维与版本机制**：原生适配 Sing-box 1.12+ 新版配置规范；全组件托管至 `systemd` 实现重启自恢复；支持重装保留原端口与密钥；内置 `nyx` 中文运维面板与带语法预检的 `nyx self-update` 在线自更新机制。

---

## 🚀 快速开始

### 1. 交互式一键部署（推荐新手）

使用 `root` 权限登录 VPS，执行：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USER/Nyx/main/nyx.sh)
```

> 常规 VPS 与一般跨境线路建议直接按回车选择默认的 **方案 A（VLESS-Reality-Vision + Hysteria2 + Argo 双路径）**。

### 2. 无交互极客一行流（支持自动优选 SNI）

```bash
AUTO_MODE=1 PROTOCOLS="A" SNI="auto" bash <(curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USER/Nyx/main/nyx.sh)
```

---

## 📦 可选协议矩阵

| 编号 | 协议名称 | 底层核心 | 传输 / 特性 | 适用场景 |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **VLESS-Reality-Vision** | Sing-box | TCP + Vision + Reality | 日常主力直连、免证书、高抗封锁 |
| **2** | **Hysteria2** | Sing-box | QUIC/UDP + 可选端口跳跃 | 一般线路晚高峰丢包、4K 提速利器 |
| **3** | **Argo 双路径隧道** | Sing-box + Cloudflared | VLESS-WS + Trojan-WS + ECH + 5 优选域名 | 支持固定 Token 或临时隧道，极端拥堵兜底 |
| **4** | **TUIC v5** | Sing-box | QUIC + BBR + 0-RTT + Native UDP | 低延迟游戏、实时语音视频 |
| **5** | **AnyTLS** | Sing-box | TLS + 动态 Padding 策略 | 新一代抗特征检测 TCP 协议 |
| **6** | **VLESS-Reality-gRPC** | Sing-box | gRPC (`gun`) + Reality | 适配特定多路复用网络环境 |
| **7** | **Snell v4 双栈** | Snell 官方 | 原生 `::0` 双栈独立输出 v4/v6 | Surge / Clash Verge Rev / Mihomo 专属 |
| **8** | **Mieru (TCP)** | Mieru 官方 | TCP + 低复用高隐蔽 | 强抗 DPI 深度包检测 |
| **9** | **Sudoku** | Sudoku 官方 | AEAD + 动态填充 | Mihomo 内核原生适配 |
| **10** | **Shadowsocks** | Sing-box | `aes-128-gcm` 双栈 | 轻量级备用直连 |

---

## 🕵️ 伪装域名 (SNI) 智能优选引擎

部署向导第 3 步会自动呼出 SNI 优选器，部署后也可随时执行 `nyx sni` 单独调用：

1. **全球高质大站并发体检**：20 线程并发检测 30 个全球科技大站，过滤 Cloudflare 边缘站并强制核验 `X25519`，按本机实时握手延迟排出 Top 8。
2. **本机同网段 `/24` 隐蔽邻居扫描**：扫描同机房 `/24` 网段开放 443 的邻居站点，提取 DER 证书真实域名并执行完整 Reality 复检，实现同机房低延迟且彻底避开公共靶点。
3. **自定义域名 4 重深度体检**：输入任意域名即时输出 TLS 1.3 / ALPN `h2` / X25519 / 证书有效性完整体检报告。
4. **无损热更换**：选定新域名后一键热更新 `singbox.json` 与订阅文件并平滑重启，**不改端口、不换密钥、不影响其他协议**。

---

## 🛠️ 运维命令与管理面板

安装完成后，全局命令 `nyx` 会自动注册至 `/usr/local/bin/nyx`。终端直接输入 `nyx` 即可打开中文交互面板：

```text
nyx                # 呼出交互式中文运维面板
nyx info           # 查看所有节点链接与订阅地址
nyx status         # 查看 Systemd 服务状态、已放行端口与端口跳跃规则
nyx sni            # 启动 SNI 智能优选引擎并一键热更换 Reality 伪装域名
nyx sub-on [分钟]  # 临时开启订阅服务 (默认 15 分钟后自动关闭)
nyx sub-off        # 立即关闭订阅服务并撤回订阅端口防火墙规则
nyx restart        # 重启所有已启用的 Nyx 服务
nyx update         # 在线更新 Sing-box / Cloudflared 核心至最新官方版
nyx self-update    # 检查 GitHub 远端版本并安全自更新 Nyx 脚本 (含语法预检)
nyx outbound       # 一键切换出站优先级 (IPv4优先 / IPv6优先 / 仅IPv4)
nyx version        # 查看 Nyx 脚本版本、配置版本与核心组件版本
nyx install        # 重新选择协议组合 (默认保留原端口与密钥)
nyx uninstall      # 彻底卸载并自动回滚所有防火墙与端口跳跃规则
```

---

## ⚙️ 无交互环境变量一览

| 环境变量 | 可选值 / 示例 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- |
| `AUTO_MODE` | `1` / `0` | `0` | 设为 `1` 开启全自动无交互部署 |
| `PROTOCOLS` | `A` / `B` / `C` 或 `"1 2 3"` | `A` | 指定预设方案或自定义协议序号 |
| `SNI` | `auto` 或 具体域名 | `www.microsoft.com` | 设为 `auto` 自动测速优选本机最快大站 |
| `CERT_MODE` | `self` / `acme` | `self` | 自签证书 或 Let's Encrypt 正式证书 |
| `ACME_DOMAIN` | `node.example.com` | 空 | `CERT_MODE=acme` 时的解析域名 |
| `ARGO_TOKEN` | Cloudflare Tunnel Token | 空 | 填写后启用固定隧道，留空为临时隧道 |
| `ARGO_DOMAIN` | `argo.example.com` | 空 | 固定 Argo 隧道绑定的域名 |
| `HY2_HOP_RANGE` | `32000-32050` / `none` | `none` | Hysteria2 UDP 端口跳跃范围 |
| `ENABLE_TFO` | `0` / `1` | `0` | 是否启用 TCP Fast Open |
| `OUTBOUND_STRATEGY` | `prefer_ipv4` / `prefer_ipv6` / `ipv4_only` | `prefer_ipv4` | Sing-box 出站 IP 优先级 |
| `SUB_TIMEOUT` | `900` / `0` | `900` | 订阅服务自动关闭秒数（`0` 为常驻） |
| `KEEP_CREDS` | `1` / `0` | `1` | 重跑部署时是否保留历史端口与密钥 |

---

## 📂 目录与服务规范

* **运行目录**：`/opt/nyx/`（核心二进制、配置文件、证书、`info.txt`）
* **持久配置**：`/etc/nyx/`（`version`、`ports.env`、`creds.env`、`opened_ports.list`、`hy2_hop.conf`）
* **订阅目录**：`/var/www/nyx/<32位随机Token>/`
* **内核调优**：`/etc/sysctl.d/99-nyx-net.conf`
* **Systemd 服务**：`nyx-singbox` / `nyx-argo-router` / `nyx-cloudflared` / `nyx-snell` / `nyx-sudoku` / `nyx-sub` / `nyx-hy2-hop`

---

## 📋 版本迭代记录 (Changelog)

### `v1.0.1` (2026-12-22)
* 🐛 **适配 Sing-box 1.12.0+ 新版规范**：将已废弃的出站 `domain_strategy` 迁移至官方标准 `dns` (`local`) + `domain_resolver` + `route.default_domain_resolver`，彻底解决新版本核心配置校验报错问题。
* 🛡️ **增强出站切换安全性**：`nyx outbound` 同步升级为 `domain_resolver` 写法，并在写入后新增 `sing-box check` 语法预检与失败自动回滚保护。

### `v1.0.0` (2026-12-21)
* 🎉 **Nyx 首个正式发布版**：完成模块化架构重构与 `nyx` 全链路命名空间统一。
* ✨ 新增 4 套场景化协议组合 + 10 协议自由多选部署向导。
* ✨ 新增自主设计的 Reality SNI 智能优选引擎（大站并发测速、`/24` 同网段邻居扫描、自定义域名 4 重体检、一键热更换）。
* ✨ 新增语义化版本管理（`nyx version`）与带语法预检的在线自更新机制（`nyx self-update`）。
* ✨ 新增双证书（自签 / ACME）、双 Argo（固定 Token / 临时隧道）与 Hysteria2 UDP 端口跳跃及开机自恢复。
* 🔒 加固安全策略：独立凭证隔离、离散端口分配、15 分钟限时订阅与卸载全量防火墙回滚。

---

## ⚠️ 免责声明

本项目仅供网络运维技术研究、Linux 系统调优与代理协议学习使用。请严格遵守所在国家及地区的法律法规，切勿用于任何违法或危害网络安全的用途。
