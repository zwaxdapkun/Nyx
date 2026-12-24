# Nyx 升级指南（任意旧版本 → 最新版）

适用于已部署 Nyx v1.0.0 / v1.0.1 / v1.0.2 / v1.0.3 的 VPS，升级到最新 Release，
保留原有端口与密钥，客户端直连配置无需重新导入。

> 先看你现在的版本：**v1.0.3 及以后**可直接 `nyx self-update`
> （走 GitHub Release + SHA256SUMS 校验，拒绝降级），再同方案
> `nyx install` 保留端口密钥重新部署即可，例如 v1.0.3 → v1.0.4。
> **v1.0.3 之前**的自更新是旧机制（拉取 main 分支、无哈希校验），
> 首次跨到 v1.0.3 请按本指南手动校验升级。

## 0. 确认当前方案

```bash
nyx status        # 看服务与已放行端口
nyx info          # 看当前协议组合
```

记下你当时选的方案（A / B / C / D 自定义）。重装时必须选同一个，
选错会导致节点增减、端口台账变化。记不清就看 info 里的协议列表对照：
只有 Reality+Argo 是 A；多 AnyTLS 是 B；Reality+AnyTLS+Hy2 无 Argo 是 C。

## 1. 备份现有配置

v1.0.4 起可直接 `nyx backup` 打包；旧版本手动备份：

```bash
cp -a /etc/nyx /etc/nyx.bak-$(nyx version 2>/dev/null | grep -oE 'v[0-9.]+' | head -1)
cp -a /opt/nyx/info.txt /root/info-backup.txt 2>/dev/null || true
cp /usr/local/bin/nyx /usr/local/bin/nyx.bak
```

## 2. 下载最新版脚本并校验

把 `v1.0.4` 换成目标版本号（见 GitHub Releases 最新版）：

```bash
cd /tmp
curl -fsSLO https://raw.githubusercontent.com/zwaxdapkun/Nyx/v1.0.4/nyx.sh
curl -fsSLO https://github.com/zwaxdapkun/Nyx/releases/download/v1.0.4/SHA256SUMS
grep nyx.sh SHA256SUMS | sha256sum -c -
```

必须看到 `nyx.sh: OK` 才继续；校验失败说明下载不完整或被篡改，删掉重下，
不要执行。

## 3. 替换脚本

```bash
install -m 755 /tmp/nyx.sh /usr/local/bin/nyx
nyx version
```

确认显示目标版本号。

## 4. 重新安装（保留端口与密钥）

```bash
nyx install
```

向导要点：

- **方案选你原来的**（第 0 步确认的那个），不要无脑回车——默认是方案 A。
- 保留历史端口/密钥选**保留**（默认即保留）。
- 其余选项回车用默认即可。
- Hysteria2 混淆（salamander）对存量升级默认保持关闭，旧客户端配置
  不受影响；想开启在向导里选开，开启后 Hy2 节点需重新导入。

## 5. 验证

```bash
nyx status
```

- 部署结尾的健康检查应显示服务全部运行中；
- 客户端测直连节点（Reality / AnyTLS / Hy2）：无需重导，应直接可连；
- **Argo 临时隧道域名会变**：Argo 节点需更新一次订阅
  （`nyx sub-on 15` 后在客户端更新订阅，或 `nyx info` 查看新链接），
  固定隧道不受影响；
- 导入完毕后 `nyx sub-off` 关闭订阅端口。

## 6. 出问题时回滚

```bash
cp /usr/local/bin/nyx.bak /usr/local/bin/nyx
nyx install    # 用旧脚本按原方案重装，端口密钥仍保留
```

配置备份在 `/etc/nyx.bak-*`，需要时可对照恢复。

## 常见情况

- **服务 active 但代理连不上**：按本指南重装通常可恢复（刷新配置与隧道）。
  重装后仍不通，多为 IP/端口被封或云安全组问题，检查安全组放行与
  `journalctl -u nyx-singbox -n 30 --no-pager` 日志。
- **NAT 小鸡**：确认转发端口与部署端口一致；Argo 路径不依赖入站端口，
  可作兜底。
- **升级后想开新功能**（混淆、跳跃 auto）：重跑 `nyx install` 在向导里
  开启即可，端口密钥继续保留。
