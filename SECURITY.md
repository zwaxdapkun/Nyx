# 安全策略

## 报告漏洞

发现安全问题请通过 GitHub 的 **Security Advisories**（仓库 Security 页 →
Report a vulnerability）私下报告，不要直接开公开 Issue。报告请包含：
影响版本、复现步骤、影响范围。我们会尽快确认并在修复后公开致谢（如你愿意）。

## 信任模型（请在以 root 运行前了解）

Nyx 是以 root 运行的单文件 Bash 部署脚本。运行它等于把服务器的完全
控制权交给脚本内容本身，请先审查再执行。

v1.0.3 起的供应链措施：

- 全部第三方组件（sing-box、cloudflared、Snell、Mieru、Sudoku、acme.sh）
  锁定具体版本并内置 sha256，下载校验通过才落盘；
- `nyx self-update` 只从本仓库 GitHub Release 下载，并校验 Release 附带的
  `SHA256SUMS`，拒绝降级；
- 无 `curl | sh`，不追踪 `latest`。

仍需注意：

- 订阅服务为明文 HTTP + 随机 Token 路径，限时开启、到期自动撤回防火墙；
  建议优先 `nyx qr` 扫码导入，或导入后立即 `nyx sub-off`。
- Argo 临时隧道依赖 Cloudflare 边缘与内置优选域名，可用性与流量可见性
  受 Cloudflare 条款约束；敏感场景请用固定隧道或直连协议。
- 凭证保存在 `/etc/nyx/creds.env`（600 权限）；服务器被入侵即全部泄露，
  请妥善保管 SSH 访问。

## 支持版本

仅最新 Release 接受安全修复。
