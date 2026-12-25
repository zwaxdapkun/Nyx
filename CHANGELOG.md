# 更新日志

格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循语义化版本。

## [1.0.6] - 2026-12-25

主题：可诊断性与客户端提示建议；v1.0 系列收官版，后续转入 v1.1
方向思考。不加新协议，不改变默认出站与 DNS。

### 新增
- `nyx doctor` 只读诊断：检查配置、应运行服务、监听端口、Hy2 一致性、
  Argo/WARP/IP 证书状态、默认 DNS 体检、地址族、BBR 与资源；不改配置、
  不重启服务，输出遮蔽敏感信息。`nyx doctor --sni` 额外复检当前
  Reality SNI 的外部 TLS 目标。
- README / README.en 客户端选择提示：基于有限实测给出 iOS、Android、PC
  的优先尝试顺序与测试边界，并补充安卓直连超时、TUIC 失败与 Hy2
  不通的通用排查；是提示建议，不作全面兼容保证。

### 变更
- 措辞审计断言扩展：文档有限测试边界、折叠 Q&A 与禁用表述纳入 CI 检查。

## [1.0.5] - 2026-12-24

主题：英文文档、部署体检与 BBR 检测、IPv6 完整性；轻负担，不加新协议。

### 新增
- 英文文档 README.en.md：独立英文版（非逐句对照），中文 README 顶部
  语言切换链接；交互面板为中文界面，文档中已注明。
- 部署前体检：向导清屏后打印内存/CPU/磁盘/内核摘要，低配给出方案
  建议；只读、不阻断，`NYX_SKIP_PREFLIGHT=1` 可跳过。
- BBR 支持检测：不支持时明示跳过该项、其余调优照常，应用后报告
  生效或降级。

### 修复
- IPv6 完整性：纯 IPv6 下出站策略自动切可用地址族并提示；订阅一键
  导入补 v6 方括号编码；域名 ACME 纯 v6 加 `--listen-v6`；IP 证书
  跳过原因区分 NAT 与无 IPv4；IPv6 探测过滤回环/链路本地/ULA。
- 部署体检打印位置：移入向导清屏之后，选方案前看得见。
- 横幅转义残留：修正末尾反斜杠，不再显示字面 `\033[0m`。

## [1.0.4] - 2026-12-24

主题：WARP 解锁与 IP 证书加密订阅补齐、实机问题清零、文档与社区。

### 新增
- WARP 路由层解锁（默认关）：指定域名经 Cloudflare WARP 出站、其余直连，
  清单可用 `WARP_UNLOCK_DOMAINS` 自定义；注册失败降级全直连。
- IP 证书加密订阅（默认关）：Let's Encrypt 短效 IP 证书（160 小时，
  自动续期）为订阅提供 HTTPS；签发失败降级 HTTP 并警告，节点不受影响。
- `nyx backup` / `nyx restore` 配置打包与恢复（完整性校验、拒绝路径穿越）。
- 防火墙变更审计日志 `/etc/nyx/audit.log`，卸载时保留副本并在报告引用。
- 服务自动拉起补齐（hy2-hop、mita drop-in）；`nyx status` 增加连接数概览。
- README 常见问题 Q&A（折叠分组）、UPGRADE.md、CONTRIBUTING.md 与
  Issue/PR 模板；措辞审计断言进 CI。

### 修复
- `nyx status` 中 inactive 重复打印。
- 部署健康检查误报未选协议的残留 unit；部署时清理未选协议残留
  （mita 包仅清理带 Nyx 安装标记的，防误删用户自有）。
- /24 邻居扫描增加滥用投诉风险警告与二次确认（默认不扫）。

## [1.0.3] - 2026-12-23

主题：可信线 + Hysteria2 补强——下载可验证、失败看得见、老用户升级零感知。

### 新增
- Hysteria2 salamander 混淆：全新安装默认开、v1.0.2 存量升级保持关（免重导），
  向导与 `HY2_OBFS` 可开关；每机独立随机混淆密码，开关往返不换密码。
- Hysteria2 跳跃端口 `HY2_HOP_RANGE=auto`：每机随机生成宽 80 区间并持久化，
  手动指定保留；跳跃功能本身仍默认关。
- `tests/` 回归测试（89 断言）与 GitHub Actions CI；Release 自动生成
  `SHA256SUMS` 附件。
- 部署结尾逐服务健康检查，部分失败如实汇总并给出排查命令。
- 安装标记 `/etc/nyx/install-manifest.env` 与 sysctl 部署前快照。
- SECURITY.md 与本更新日志。

### 变更
- 全部组件版本锁定（sing-box 1.14.10、cloudflared 2026.12.2、Snell 4.1.1、
  Mieru 3.41.0、Sudoku v0.5.2-2、acme.sh 3.1.8）+ sha256 校验下载：
  临时下载 → 校验 → 原子替换，校验失败不落盘、不触碰已有文件。
- `nyx update`：先下载校验（旧服务保持运行）→ 备份 → 替换 → 验活，
  失败自动回滚并如实报告。
- `nyx self-update`：改走 GitHub Release + `SHA256SUMS` 校验，拒绝降级，
  不再拉取 main 分支。
- 卸载按安装标记精确清理：acme.sh（Nyx 安装整清含续期 cron，用户原有仅删
  Nyx 域名证书）、sysctl 运行时参数按快照还原、防火墙回滚逐条校验、
  nyx-hy2-hop unit 无条件清理；输出三段式报告（已清理 / 保留项及原因 /
  清理失败），有失败退出码为 1。
- 限时订阅到期自动撤回防火墙放行（此前仅关进程）。
- README 与脚本内绝对化措辞改为可验证表述。

### 移除
- `nyx qr` 扫码后的完整 URI 明文回显。
- acme.sh 的 `curl | sh` 安装方式；全部 `latest` 追踪下载。

### 已知限制
- Mieru / Sudoku 上游仅提供 amd64/arm64 资产，其他架构选择它们会明确报错，
  不会安装未校验文件。
- 存量升级（无安装标记/快照）的卸载为降级路径：报告中明示未动项与
  sysctl 重启后恢复。

## [1.0.2] - 2026-12-23
- 单 Argo 隧道三路径（VMess/VLESS/Trojan，ECH 默认关可选）；默认方案重构
  与 `clash.yaml`/`clash-legacy.yaml` 双 YAML；单机随机 AnyTLS padding、
  443 优先、终端二维码；TUI 与 README 升级。

## [1.0.1] - 2026-12-22
- 适配 sing-box 1.12+ 规范（dns + domain_resolver）；出站切换加配置预检与回滚。

## [1.0.0] - 2026-12-21
- 首个正式版：模块化架构、4 套预设 + 10 协议多选、SNI 优选引擎、
  语义化版本与自更新、防火墙台账回滚。
