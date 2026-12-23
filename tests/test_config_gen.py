#!/usr/bin/env python3
"""配置生成回归测试: 从 nyx.sh 抽取内嵌 Python 生成器, 以固定环境运行并断言输出。

覆盖:
- obfs 开: singbox 入站含 salamander 块; URI 含 obfs 参数; 双 YAML 含 obfs 字段
- obfs 关: 以上皆无 (存量升级零感知)
- 跳跃开: URI mport + YAML ports 区间一致
- 静态: 全部内嵌 Python 段可编译
"""
import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(__file__), "..")
SRC = open(os.path.join(ROOT, "nyx.sh"), encoding="utf-8").read()
BLOCKS = re.findall(r"<<'PYEOF'\n(.*?)\nPYEOF", SRC, re.S)

PASS = FAIL = 0


def check(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  ok - {name}")
    else:
        FAIL += 1
        print(f"  FAIL - {name}")


def find_block(marker):
    for b in BLOCKS:
        if marker in b:
            return b
    raise AssertionError(f"block not found: {marker}")


BASE_ENV = {
    "WORK_DIR": "", "node_tag": "Nyx", "ENABLE_TFO": "0", "ENABLE_ECH": "0",
    "direct_host": "203.0.113.10", "direct_yaml_host": "203.0.113.10",
    "server_ip": "203.0.113.10", "server_ipv6": "", "argo_domain": "",
    "REALITY_SNI": "www.microsoft.com", "TLS_SNI": "www.microsoft.com",
    "TLS_IS_OFFICIAL": "0", "OUTBOUND_STRATEGY": "prefer_ipv4",
    "P_ARGO": "0", "P_REALITY_VISION": "1", "P_REALITY_GRPC": "0",
    "P_ANYTLS": "1", "P_HY2": "1", "P_TUIC": "0", "P_SS": "0",
    "P_SNELL": "0", "P_MIERU": "0", "P_SUDOKU": "0",
    "p_argo_vl": "20001", "p_argo_vm": "20002", "p_argo_tr": "20003",
    "p_rel_v": "20004", "p_rel_g": "20005", "p_anytls": "20006",
    "p_hy2": "20007", "p_tuic": "20008", "p_ss": "20009",
    "p_snell": "20010", "p_mieru": "20011", "p_sudoku": "20012",
    "uuid_argo_vl": "11111111-1111-1111-1111-111111111111",
    "uuid_argo_vm": "22222222-2222-2222-2222-222222222222",
    "uuid_argo_tr": "33333333333333333333333333333333",
    "uuid_rel_v": "44444444-4444-4444-4444-444444444444",
    "uuid_rel_g": "55555555-5555-5555-5555-555555555555",
    "uuid_tuic": "66666666-6666-6666-6666-666666666666",
    "urlpath_vl": "vl-aaaaa", "urlpath_vm": "vm-bbbbb", "urlpath_tr": "tr-ccccc",
    "grpc_service": "gr-ddddd", "reality_priv": "privkey", "reality_sid": "abcd1234",
    "reality_pub": "pubkey", "pass_anytls": "anytlspass", "pass_hy2": "hy2pass",
    "pass_tuic": "tuicpass", "pass_ss": "sspass", "pass_snell": "snellpass",
    "pass_mieru": "mierupass", "pass_sudoku": "sudokupass",
    "ss_method": "2022-blake3-aes-128-gcm", "anytls_padding_json": "[]",
    "mieru_user": "mu_test", "snell_ok": "0", "mieru_ok": "0", "sudoku_ok": "0",
    "hy2_hop_active": "0", "hy2_hop_start": "", "hy2_hop_end": "",
    "hy2_obfs_active": "0", "pass_hy2_obfs": "",
}


def run_generators(env_overrides):
    work = tempfile.mkdtemp()
    env = dict(os.environ)
    env.update(BASE_ENV)
    env.update(env_overrides)
    env["WORK_DIR"] = work
    for marker in ("hy2_inbound", "obfs_q"):
        code = find_block(marker)
        r = subprocess.run([sys.executable, "-c", code], env=env,
                           capture_output=True, text=True)
        assert r.returncode == 0, f"{marker} failed: {r.stderr[-800:]}"
    out = {}
    for name in ("singbox.json", "nodes.txt", "clash.yaml", "clash-legacy.yaml"):
        path = os.path.join(work, name)
        out[name] = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
    return out


def hy2_inbound(singbox_json):
    cfg = json.loads(singbox_json)
    return next(i for i in cfg["inbounds"] if i["type"] == "hysteria2")


print("[embedded python compiles]")
for i, b in enumerate(BLOCKS):
    try:
        compile(b, f"<block{i}>", "exec")
        check(True, f"block {i} compiles")
    except SyntaxError as e:
        check(False, f"block {i} compiles ({e})")

print("[obfs on + hop on]")
out = run_generators({
    "hy2_obfs_active": "1", "pass_hy2_obfs": "obfspass123",
    "hy2_hop_active": "1", "hy2_hop_start": "31000", "hy2_hop_end": "31080",
})
inb = hy2_inbound(out["singbox.json"])
check(inb.get("obfs") == {"type": "salamander", "password": "obfspass123"},
      "singbox inbound obfs block")
check("&obfs=salamander&obfs-password=obfspass123" in out["nodes.txt"],
      "URI carries obfs params")
check("&mport=31000-31080" in out["nodes.txt"], "URI carries mport")
for name in ("clash.yaml", "clash-legacy.yaml"):
    check("obfs: salamander" in out[name] and 'obfs-password: "obfspass123"' in out[name],
          f"{name} carries obfs fields")
    check("ports: 31000-31080" in out[name], f"{name} carries hop ports")

print("[obfs off + hop off: legacy-identical surface]")
out = run_generators({})
inb = hy2_inbound(out["singbox.json"])
check("obfs" not in inb, "singbox inbound has no obfs key")
check("obfs" not in out["nodes.txt"], "URI has no obfs params")
check("mport" not in out["nodes.txt"], "URI has no mport")
for name in ("clash.yaml", "clash-legacy.yaml"):
    check("obfs" not in out[name], f"{name} has no obfs fields")
    check("ports:" not in out[name], f"{name} has no hop ports")
check("hysteria2://hy2pass@203.0.113.10:20007?sni=www.microsoft.com&insecure=1#Nyx-Hysteria2"
      in out["nodes.txt"], "URI exact legacy form")

print(f"config_gen: PASS={PASS} FAIL={FAIL}")
sys.exit(1 if FAIL else 0)
