#!/usr/bin/env bash
# 查询两个上游仓库的最新提交，和 scripts/state.json 里记录的已同步版本比对。
set -euo pipefail

api() { curl -fsSL -H 'User-Agent: hongguo-upstream-sync' -H "Authorization: Bearer ${GH_TOKEN:-none}" "$1"; }

latest() {
  api "https://api.github.com/repos/$1/commits?per_page=1" |
    python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["sha"])'
}

h=$(latest N3urda/hongguoTV)
g=$(latest DearLicy/dramora)
oldh=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['hongguo'])")
oldg=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['guomu'])")

changed=true
if [ "$h" = "$oldh" ] && [ "$g" = "$oldg" ]; then changed=false; fi

echo "上游 hongguo=${h:0:7}（已同步 ${oldh:0:7}）"
echo "上游 dramora=${g:0:7}（已同步 ${oldg:0:7}）"
echo "上游是否有更新：$changed"

{
  echo "hongguo=$h"
  echo "guomu=$g"
  echo "changed=$changed"
} >> "${GITHUB_OUTPUT:-/dev/stdout}"
