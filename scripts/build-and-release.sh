#!/usr/bin/env bash
# 出包：果幕（强制电视布局）→ 塞入红果 assets → 红果 release → 发 GitHub Release → 回写 state。
# i短剧：出包前取 video-diy 最新正式 Release 的 APK 覆盖内置包；下载失败沿用仓库内置兜底包。
# 环境变量：UP_HONGGUO / UP_GUOMU / IDUANJU_TAG / IDUANJU_ASSET / IDUANJU_SIZE
set -euo pipefail
cd "$GITHUB_WORKSPACE"

IDUANJU_ASSET_DIR="hongguo/kotlin-tv/app/src/main/assets"
IDUANJU_APK="$IDUANJU_ASSET_DIR/iduanju.apk"

# ---------- 1. 版本号 ----------
gu=$(grep -m1 '^version:' guomu/pubspec.yaml | sed 's/^version:[[:space:]]*//')
gname=${gu%%+*}
gcode=${gu##*+}
gnext=$((gcode + 1))
sed -i "s|^version: .*|version: ${gname}+${gnext}|" guomu/pubspec.yaml

vc=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['versionCode'])")
cur_name=$(python3 -c "import json;print(json.load(open('scripts/state.json')).get('versionName','1.0.0'))")
vnext=$((vc + 1))
patch=$(printf '%s' "$cur_name" | sed -E 's/^1\.0\.//')
[ -n "$patch" ] && [ "$patch" -eq "$patch" ] 2>/dev/null || patch=0
next_patch=$((patch + 1))
vname="1.0.${next_patch}"
tag="release-${vname}"
echo "本次版本：红果 $vnext / $vname，果幕 ${gname}+${gnext}"

# ---------- 2. 签名与更新源 ----------
ks="$RUNNER_TEMP/guomu-tv-merge.keystore"
base64 -d signing/keystore.b64 > "$ks"
python3 - "$ks" <<'PY'
import json, os, sys
ks = sys.argv[1]
s = json.load(open('signing/signing.json'))
def props(path):
    with open(path, 'w') as f:
        f.write("storeFile=%s\nstorePassword=%s\nkeyAlias=%s\nkeyPassword=%s\n"
                % (ks, s['storePassword'], s['keyAlias'], s['keyPassword']))
props('hongguo/kotlin-tv/keystore.properties')
props('guomu/android/key.properties')
with open('hongguo/kotlin-tv/update.properties', 'w') as f:
    # 仓库公开，客户端匿名访问即可；不把 Actions 令牌编进安装包（避免反编译泄露）。
    f.write("owner=%s\nrepo=%s\ntoken=\n"
            % (os.environ.get('UPDATE_OWNER', 'sudq666'),
               os.environ.get('UPDATE_REPO', 'hongguoTV-guomu')))
PY

# ---------- 3. 果幕 ----------
(
  cd guomu
  flutter pub get
  flutter build apk --release --dart-define=GUOMU_FORCE_TV=true
)
cp guomu/build/app/outputs/flutter-apk/app-release.apk \
   hongguo/kotlin-tv/app/src/main/assets/guomu.apk
echo "果幕已内嵌：$(stat -c%s hongguo/kotlin-tv/app/src/main/assets/guomu.apk) 字节"

# ---------- 4. i短剧：刷新到 video-diy 最新正式 Release ----------
id_old_tag=$(python3 -c "import json;print(json.load(open('scripts/state.json')).get('iduanju', {}).get('tag', ''))")
id_new_tag="${IDUANJU_TAG:-$id_old_tag}"
id_embedded_tag="$id_old_tag"
id_embedded_size=0
id_embedded_sha=""

if [ -n "${IDUANJU_ASSET:-}" ] && [ "$id_new_tag" != "$id_old_tag" ]; then
  echo "i短剧有新版本：${id_old_tag} → ${id_new_tag}，尝试下载内置包"
  id_auth=()
  if [ -n "${GH_TOKEN:-}" ] && [ "${GH_TOKEN:-none}" != "none" ]; then
    id_auth=(-H "Authorization: Bearer $GH_TOKEN")
  fi
  id_json=$(curl -fsSL -H 'User-Agent: hongguo-upstream-sync' "${id_auth[@]}" \
    "https://api.github.com/repos/sudq666/video-diy/releases/tags/$id_new_tag")
  id_url=$(printf '%s' "$id_json" | python3 -c '
import sys, json
r = json.load(sys.stdin)
assets = [a for a in r.get("assets", []) if a.get("name", "").endswith(".apk")]
print(assets[0]["browser_download_url"] if assets else "")
')
  if [ -n "$id_url" ]; then
    if curl -fsSL -H 'User-Agent: hongguo-upstream-sync' -o "$IDUANJU_APK" "$id_url"; then
      aapt2="$ANDROID_HOME/build-tools/36.0.0/aapt2"
      id_badging=$("$aapt2" dump badging "$IDUANJU_APK" 2>/dev/null | head -1 || true)
      case "$id_badging" in
        *"package: name='app.iduanju'"*)
          id_embedded_tag="$id_new_tag"
          id_embedded_size=$(stat -c%s "$IDUANJU_APK")
          id_embedded_sha=$(sha256sum "$IDUANJU_APK" | cut -d' ' -f1)
          echo "i短剧已刷新：$id_new_tag，$id_embedded_size 字节"
          ;;
        *)
          echo "i短剧下载包校验未通过（$id_badging），回退仓库内置兜底包"
          git checkout -- "$IDUANJU_APK"
          ;;
      esac
    else
      echo "i短剧下载失败，回退仓库内置兜底包"
      git checkout -- "$IDUANJU_APK"
    fi
  else
    echo "i短剧 Release 未找到 APK，沿用仓库内置兜底包"
  fi
else
  echo "i短剧无更新，沿用仓库内置包（$id_old_tag）"
fi

if [ -z "$id_embedded_sha" ]; then
  id_embedded_size=$(stat -c%s "$IDUANJU_APK")
  id_embedded_sha=$(sha256sum "$IDUANJU_APK" | cut -d' ' -f1)
fi

# ---------- 5. 红果 ----------
(
  cd hongguo/kotlin-tv
  chmod +x gradlew
  HONGGUOTV_VERSION_CODE="$vnext" HONGGUOTV_VERSION_NAME="$vname" \
    ./gradlew :app:assembleRelease --console=plain
)
apk="hongguo/kotlin-tv/app/build/platform/outputs/apk/release/app-release.apk"
[ -f "$apk" ] || { echo "没有找到红果 release 产物"; exit 1; }

# 把默认版本号也写回，保证本地再编时一致（兜底回写失败不阻断发版）
sed -i "s/?: 2600000[0-9][0-9]/?: $vnext/" hongguo/kotlin-tv/app/build.gradle.kts || true
sed -i "s/System.getenv(\"HONGGUOTV_VERSION_NAME\") ?: \"[^\"]*\"/System.getenv(\"HONGGUOTV_VERSION_NAME\") ?: \"$vname\"/" hongguo/kotlin-tv/app/build.gradle.kts || true

# ---------- 6. 发布 ----------
sha=$(sha256sum "$apk" | cut -d' ' -f1)
size=$(stat -c%s "$apk")
out="hongguo-tv-${vname}.apk"
cp "$apk" "$out"
gvcode=$("$ANDROID_HOME"/build-tools/36.0.0/aapt2 dump badging "$apk" 2>/dev/null | head -1 || true)

cat > "$RUNNER_TEMP/notes.md" <<NOTES
自动跟随上游：hongguo ${UP_HONGGUO:0:7} / dramora ${UP_GUOMU:0:7} / i短剧 ${id_embedded_tag}

- 果幕 ${gname}+${gnext}，编译期强制电视布局（GUOMU_FORCE_TV=true）
- i短剧 ${id_embedded_tag}，随红果安装包内嵌下发
- 在线更新镜像优先（gh-proxy.com）→ api.github.com 直连兜底
- 内嵌应用安装/更新仍由红果开发者模式里单独一步完成

versionCode=$vnext
versionName=$vname
minSdk=24
size=$size
sha256=$sha
NOTES

for attempt in 1 2 3; do
  if gh release create "$tag" "$out" \
      --title "$vname" \
      --notes-file "$RUNNER_TEMP/notes.md"; then
    break
  fi
  if [ "$attempt" -lt 3 ]; then
    echo "发版第 $attempt 次返回错误，10 秒后重试..."
    sleep 10
  else
    echo "发版三次均失败"
    exit 1
  fi
done

# ---------- 7. 回写状态 ----------
python3 - "$vnext" "$vname" "$UP_HONGGUO" "$UP_GUOMU" "$id_embedded_tag" "$IDUANJU_ASSET" "$id_embedded_size" "$id_embedded_sha" <<'PY'
import json, sys
vc, vname, h, g, id_tag, id_asset, id_size, id_sha = sys.argv[1:9]
id_size = int(id_size)
p = 'scripts/state.json'
s = json.load(open(p))
s['versionCode'] = int(vc)
s['versionName'] = vname
s['hongguo'] = h
s['guomu'] = g
if id_tag:
    s['iduanju'] = {
        'tag': id_tag,
        'asset': id_asset,
        'size': id_size,
        'sha256': id_sha,
    }
json.dump(s, open(p, 'w'), ensure_ascii=False, indent=2)
open(p, 'a').write("\n")
PY

# 不把现场下载的 i短剧 APK 反复提交进仓库（仓库只保留当前内置兜底包）。
git checkout -- "$IDUANJU_APK" 2>/dev/null || true

git config user.name "upstream-bot"
git config user.email "upstream-bot@users.noreply.github.com"
# 只回写版本台账；出包产物 APK、现场并入的上游文档/杂物不提交进 main
git add scripts/state.json guomu/pubspec.yaml hongguo/kotlin-tv/app/build.gradle.kts
git commit -m "chore: 跟随上游出 $vname（$tag）" || echo "没有需要提交的改动"
git push
