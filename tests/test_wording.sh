#!/usr/bin/env bash
# 措辞审计: 模板残留与营销表述不得出现在 nyx.sh / README.md
# 豁免: CHANGELOG.md 历史条目、本测试文件自身
set -u
cd "$(dirname "$0")/.."
fail=0; n=0
for pat in '上传到你的 GitHub' '请修改链接' '智能优选引擎' '智能优选' \
           '终极兼容' '全端兼容' '零门槛' '无痕' '自主设计' '一键搞定'; do
    n=$((n+1))
    if grep -n "$pat" nyx.sh README.md >/dev/null 2>&1; then
        echo "  FAIL - wording '$pat' found:"
        grep -n "$pat" nyx.sh README.md | head -5
        fail=1
    else
        echo "  ok - no '$pat'"
    fi
done
echo "wording assertions: $n"
exit $fail
