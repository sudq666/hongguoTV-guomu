#!/usr/bin/env bash
# 出包：果幕（强制电视布局）→ 塞进红果 assets → 红果 release → 发 GitHub Release → 回写 state。
set -euo pipefail
cd "$GITHUB_WORKSPACE"

# ---------- 1. 版本号 ----------
gu=$(grep -m1 '^version:' guomu/pubspec.yaml | sed 's/^version:[[:space:]]*//')
gname=${gu%%+*}
gcode=${gu##*+}
gnext=$((gcode + 1))
sed -i "s|^version: .*|version: ${gname}+${gnext}|" guomu/pubspec.yaml

vc=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['versionCode'])")
pn=$(python3 -c "import json;print(json.load(open('scripts/state.json'))['versionPrefix'])")
vnext=$((vc + 1))
sw=$((vnext - 260000004))
vname="${pn}-guomu.switch.${sw}"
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
    f.write("owner=%s\nrepo=%s\ntoken=%s\n"
            % (os.environ.get('UPDATE_OWNER', 'sudq666'),
               os.environ.get('UPDATE_REPO', 'hongguoTV-guomu'),
               os.environ['GH_TOKEN']))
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

# ---------- 4. 红果 ----------
(
  cd hongguo/kotlin-tv
  chmod +x gradlew
  HONGGUOTV_VERSION_CODE="$vnext" HONGGUOTV_VERSION_NAME="$vname" \
    ./gradlew :app:assembleRelease --console=plain
)
apk="hongguo/kotlin-tv/app/build/platform/outputs/apk/release/app-release.apk"
[ -f "$apk" ] || { echo "没有找到红果 release 产物"; exit 1; }

# 把默认版本号也写回，保证本地再编时一致
sed -i "s/?: 2600000[0-9][0-9]/?: $vnext/" hongguo/kotlin-tv/app/build.gradle.kts
sed -i "s/\"${pn}-guomu\.switch\.[0-9]*\"/\"$vname\"/" hongguo/kotlin-tv/app/build.gradle.kts

# ---------- 5. 发布 ----------
sha=$(sha256sum "$apk" | cut -d' ' -f1)
size=$(stat -c%s "$apk")
out="hongguoTV-$vname.apk"
cp "$apk" "$out"
gvcode=$("$ANDROID_HOME"/build-tools/36.0.0/aapt2 dump badging "$apk" 2>/dev/null | head -1 || true)

gh release create "switch-$vnext" "$out" \
  --title "$vname" \
  --notes "自动跟随上游：hongguo ${UP_HONGGUO:0:7} / dramora ${UP_GUOMU:0:7}

- 果幕 ${gname}+${gnext}，编译期强制电视布局（GUOMU_FORCE_TV=true）
- 在线更新镜像优先（gh-proxy.com）→ api.github.com 直连兜底
- 果幕安装/更新仍由红果设置里单独一步完成

APK 大小 $size 字节
sha256=$sha"

# ---------- 6. 回写状态 ----------
python3 - "$vnext" "$UP_HONGGUO" "$UP_GUOMU" <<'PY'
import json, sys
vc, h, g = sys.argv[1], sys.argv[2], sys.argv[3]
p = 'scripts/state.json'
s = json.load(open(p))
s['versionCode'] = int(vc)
s['hongguo'] = h
s['guomu'] = g
json.dump(s, open(p, 'w'), ensure_ascii=False, indent=2)
open(p, 'a').write("\n")
PY

git config user.name "upstream-bot"
git config user.email "upstream-bot@users.noreply.github.com"
git add -A
git commit -m "chore: 跟随上游出 $vname（switch-$vnext）" || echo "没有需要提交的改动"
git push
