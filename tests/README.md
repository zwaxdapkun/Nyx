# Nyx 回归测试

本地运行（无需 root、无需网络）：

```bash
bash tests/run_tests.sh
```

| 文件 | 覆盖 |
|---|---|
| `test_hy2_helpers.sh` | 设置持久化、salamander 开关解析矩阵（新装默认开 / 存量升级保持关）、跳跃区间校验、随机区间性质（宽 80、避已用端口）、`nyx qr` 不回显 URI |
| `test_config_gen.py` | 抽取 nyx.sh 内嵌 Python 生成器实跑：obfs 开/关、跳跃开/关时 singbox 入站、URI、clash 双 YAML 的字段一致性；obfs 关时 URI 与旧版逐字一致；全部内嵌 Python 段可编译 |
| `run_tests.sh` | 入口：`bash -n`、ShellCheck（error 级，装了才跑）、以上两组、版本号格式 |

CI（`.github/workflows/ci.yml`）在 push / PR 时跑同一入口；
Release 发布后（`.github/workflows/release.yml`）自动生成
`SHA256SUMS` 并上传为 Release 附件。

实机验收（真实 VPS + 客户端矩阵）不在自动化范围，见发版验收清单。
