#!/usr/bin/env bash
# 措辞审计: 模板残留与营销表述不得出现在 nyx.sh / README.md / README.en.md
# 文档断言: doctor 命令、有限测试边界、折叠 Q&A 与 Karing 官方渠道
# 豁免: CHANGELOG.md 历史条目、本测试文件自身
set -u
cd "$(dirname "$0")/.."
fail=0; n=0

assert_absent() {
    n=$((n+1))
    if grep -n "$1" nyx.sh README.md README.en.md >/dev/null 2>&1; then
        echo "  FAIL - wording '$1' found:"
        grep -n "$1" nyx.sh README.md README.en.md | head -5
        fail=1
    else
        echo "  ok - no '$1'"
    fi
}

assert_present() {
    # $1 = file, $2 = fixed string, $3 = label
    n=$((n+1))
    if grep -Fq "$2" "$1"; then
        echo "  ok - $3"
    else
        echo "  FAIL - $3 missing in $1: $2"
        fail=1
    fi
}

for pat in '上传到你的 GitHub' '请修改链接' '智能优选引擎' '智能优选' \
           '终极兼容' '全端兼容' '零门槛' '无痕' '自主设计' '一键搞定' \
           '差线路' '烂线路' '全平台全通' '保证可用' \
           'guaranteed to work' 'works on all platforms'; do
    assert_absent "$pat"
done

# doctor 命令在双语 README 中均有说明，且不宣传未交付参数
assert_present README.md 'nyx doctor --sni' 'zh README documents nyx doctor --sni'
assert_present README.en.md 'nyx doctor --sni' 'en README documents nyx doctor --sni'
assert_absent '--dns-compare'

# 客户端建议必须带有限测试边界
assert_present README.md '不是兼容保证' 'zh README states limited-testing boundary'
assert_present README.en.md 'not a compatibility guarantee' 'en README states limited-testing boundary'
assert_present README.md '2026-12-24 的有限测试中出现直连超时' 'zh README bounds CMFA observation'
assert_present README.en.md 'limited 2026-12-24 tests' 'en README bounds CMFA observation'

# Karing 只给官方渠道
assert_present README.md 'https://karing.app' 'zh README links Karing official site'
assert_present README.md 'https://github.com/KaringX/karing' 'zh README links Karing official GitHub'
assert_present README.en.md 'https://karing.app' 'en README links Karing official site'
assert_present README.en.md 'https://github.com/KaringX/karing' 'en README links Karing official GitHub'

# 通用排查 Q&A 存在（折叠结构由下方计数断言覆盖）
assert_present README.md '安卓直连节点超时' 'zh FAQ covers Android direct timeout'
assert_present README.md 'TUIC 显示“失败”' 'zh FAQ separates TUIC failure'
assert_present README.md 'Hysteria2 节点连不上' 'zh FAQ covers Hy2 check'
assert_present README.en.md 'Android direct nodes time out' 'en FAQ covers Android direct timeout'
assert_present README.en.md 'TUIC shows "failed"' 'en FAQ separates TUIC failure'
assert_present README.en.md 'Hysteria2 does not connect' 'en FAQ covers Hy2 check'

# Q&A 折叠结构: details 与 /details 数量相等且非零
for f in README.md README.en.md; do
    n=$((n+1))
    open_count=$(grep -c '<details>' "$f")
    close_count=$(grep -c '</details>' "$f")
    if [ "$open_count" -gt 0 ] && [ "$open_count" -eq "$close_count" ]; then
        echo "  ok - $f folded sections balanced ($open_count)"
    else
        echo "  FAIL - $f folded sections unbalanced: open=$open_count close=$close_count"
        fail=1
    fi
done

echo "wording assertions: $n"
exit $fail
