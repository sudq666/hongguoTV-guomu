#!/usr/bin/env bash
# 把上游最新源码铺到 hongguo/ 与 guomu/ 上，同时保留我们自己的文件。
# 环境变量：UP_HONGGUO / UP_GUOMU（上游提交 sha）
set -euo pipefail

UP_H="${UP_HONGGUO:?缺少 UP_HONGGUO}"
UP_G="${UP_GUOMU:?缺少 UP_GUOMU}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
conflicts="$tmp/conflicts.txt"
: > "$conflicts"

fetch_zip() { # $1 owner/repo  $2 sha  $3 目标目录 → 打印解压后的根目录
  local repo="$1" sha="$2" dest="$3"
  local hdr=(-H 'User-Agent: hongguo-upstream-sync')
  if [ -n "${GH_TOKEN:-}" ] && [ "${GH_TOKEN:-none}" != "none" ]; then
    hdr+=(-H "Authorization: Bearer $GH_TOKEN")
  fi
  curl -fsSL "${hdr[@]}" \
    "https://api.github.com/repos/$repo/zipball/$sha" -o "$tmp/up.zip"
  mkdir -p "$dest"
  unzip -qo "$tmp/up.zip" -d "$dest"
  find "$dest" -mindepth 1 -maxdepth 1 -type d | head -1
}

overlay() { # $1 目标目录  $2 上游根目录  $3 own 清单
  local target="$1" src="$2" own="$3"
  local keep="$tmp/keep_$(basename "$1")"
  mkdir -p "$keep"

  while IFS= read -r p || [ -n "$p" ]; do
    p="${p%$'\r'}"
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    [ "${p%/}" != "$p" ] && p="${p%/}"

    if [ -e "$target/$p" ]; then
      mkdir -p "$keep/$(dirname "$p")"
      cp -a "$target/$p" "$keep/$p"
      if [ -e "$src/$p" ] && ! diff -rq "$src/$p" "$target/$p" >/dev/null 2>&1; then
        echo "- \`$target/$p\`：上游也改了这个文件，已保留我们的版本，需人工看要不要吸收上游改动。" >> "$conflicts"
      fi
    else
      echo "- \`$target/$p\`：本仓库里不存在，已跳过。" >> "$conflicts"
    fi
  done < "$own"

  # 本地为深度改造/重签版：已存在的文件一律保留本地版本，上游仅并入本地没有的新文件；
  # 不加 --delete 清除本地独有文件，也不覆盖本地已改造文件，避免跟随铺包后字段/类型断链编译失败。
  rsync -a --ignore-existing --exclude '.git/' "$src/" "$target/"
}

hsrc=$(fetch_zip N3urda/hongguoTV "$UP_H" "$tmp/hongguo_up")
gsrc=$(fetch_zip DearLicy/dramora "$UP_G" "$tmp/guomu_up")

overlay hongguo "$hsrc" scripts/own-hongguo.txt
overlay guomu "$gsrc" scripts/own-guomu.txt

echo "同步完成：hongguo ${UP_H:0:7} / guomu ${UP_G:0:7}"
if [ -s "$conflicts" ]; then
  echo "以下文件与上游同名但保留我们的版本："
  cat "$conflicts"
  {
    echo "### 上游同步提示"
    cat "$conflicts"
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi
