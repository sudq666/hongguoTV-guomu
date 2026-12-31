#!/usr/bin/env bash
# 查询上游仓库的最新提交 / 最新发布，和 scripts/state.json 里记录的已同步版本比对。
# 上游：
#   hongguo = N3urda/hongguoTV（宿主源码）
#   guomu   = DearLicy/dramora（果幕源码）
#   iduanju = sudq666/video-diy（i短剧，取最新正式 Release 的 APK）
set -euo pipefail

api() {
  local hdr=(-H 'User-Agent: hongguo-upstream-sync')
  if [ -n "${GH_TOKEN:-}" ] && [ "${GH_TOKEN:-none}" != "none" ]; then
    hdr+=(-H "Authorization: Bearer $GH_TOKEN")
  fi
  curl -fsSL "${hdr[@]}" "$1"
}

latest_commit() {
  api "https://api.github.com/repos/$1/commits?per_page=1" |
    python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["sha"])'
}

latest_release() { # $1 owner/repo → 输出 tag_name<TAB>asset_name<TAB>size，失败返回非零
  api "https://api.github.com/repos/$1/releases/latest" |
    python3 -c '
import sys, json
r = json.load(sys.stdin)
assets = [a for a in r.get("assets", []) if a.get("name", "").endswith(".apk")]
if not assets:
    sys.exit(1)
a = assets[0]
print("%s\t%s\t%s" % (r.get("tag_name", ""), a.get("name", ""), a.get("size", 0)))
'
}

h=$(latest_commit N3urda/hongguoTV)
g=$(latest_commit DearLicy/dramora)

oldh=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['hongguo'])")
oldg=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['guomu'])")
old_i=$(python3 -c "import json;print(json.load(open('scripts/state.json')).get('iduanju', {}).get('tag', ''))")

# i短剧：取 video-diy 最新正式 Release；接口取不到时按未变处理，不阻断宿主/果幕跟随。
id_tag="$old_i"
id_asset=""
id_size=0
id_changed=false
if id_rel="$(latest_release sudq666/video-diy 2>/dev/null)"; then
  id_tag=$(printf '%s' "$id_rel" | cut -f1)
  id_asset=$(printf '%s' "$id_rel" | cut -f2)
  id_size=$(printf '%s' "$id_rel" | cut -f3)
  if [ "$id_tag" != "$old_i" ]; then id_changed=true; fi
else
  echo "i短剧上游 Release 接口不可用，沿用当前内置版本。"
fi

hg_changed=false
[ "$h" != "$oldh" ] && hg_changed=true
gm_changed=false
[ "$g" != "$oldg" ] && gm_changed=true

changed=false
if "$hg_changed" || "$gm_changed" || "$id_changed"; then changed=true; fi

echo "上游 hongguo=${h:0:7}（已同步 ${oldh:0:7}）"
echo "上游 dramora=${g:0:7}（已同步 ${oldg:0:7}）"
echo "上游 i短剧=${id_tag}（已同步 ${old_i}）"
echo "上游是否有更新：$changed"

{
  echo "hongguo=$h"
  echo "guomu=$g"
  echo "iduanju=$id_tag"
  echo "iduanju_asset=$id_asset"
  echo "iduanju_size=$id_size"
  echo "changed=$changed"
} >> "${GITHUB_OUTPUT:-/dev/stdout}"
