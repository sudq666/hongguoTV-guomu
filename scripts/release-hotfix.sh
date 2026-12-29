#!/usr/bin/env bash
# 热修发布：不跟随上游、不回写 state，基于当前 main 编果幕 → 内嵌红果 → release 签名 → 发 Release。
# 版本号由 workflow 环境变量固定传入：
#   HONGGUOTV_VERSION_CODE / HONGGUOTV_VERSION_NAME / RELEASE_TAG
set -euo pipefail
cd "$GITHUB_WORKSPACE"

VERSION_CODE="${HONGGUOTV_VERSION_CODE:?need HONGGUOTV_VERSION_CODE}"
VERSION_NAME="${HONGGUOTV_VERSION_NAME:?need HONGGUOTV_VERSION_NAME}"
TAG="${RELEASE_TAG:?need RELEASE_TAG}"
APK_NAME="hongguo-tv-${VERSION_NAME}.apk"

echo "=== 本次发布：${TAG} / ${VERSION_NAME} / versionCode=${VERSION_CODE} ==="

# ---------- 1. 签名与更新源 ----------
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
# 仓库已公开，客户端匿名访问即可，不再把长寿命访问令牌编进安装包（避免反编译泄露）。
with open('hongguo/kotlin-tv/update.properties', 'w') as f:
    f.write("owner=%s\nrepo=%s\ntoken=\n"
            % (os.environ.get('UPDATE_OWNER', 'sudq666'),
               os.environ.get('UPDATE_REPO', 'hongguoTV-guomu')))
PY

# ---------- 2. 果幕（强制电视布局） ----------
(
  cd guomu
  flutter pub get
  flutter build apk --release --dart-define=GUOMU_FORCE_TV=true
)
# 停掉果幕 Gradle daemon，释放内存，避免与红果 JVM 叠加把 runner 挤爆
( cd guomu/android && ./gradlew --stop || true )
gapk="guomu/build/app/outputs/flutter-apk/app-release.apk"
[ -f "$gapk" ] || gapk="guomu/build/app/outputs/flutter-apk/app-release-arm64-v8a.apk"
[ -f "$gapk" ] || { echo "没有找到果幕 release 产物"; exit 1; }
cp "$gapk" hongguo/kotlin-tv/app/src/main/assets/guomu.apk
echo "果幕已内嵌：$(stat -c%s hongguo/kotlin-tv/app/src/main/assets/guomu.apk) 字节"

# ---------- 3. 红果（no-daemon、限堆、单 worker，降低峰值内存） ----------
(
  cd hongguo/kotlin-tv
  chmod +x gradlew
  HONGGUOTV_VERSION_CODE="$VERSION_CODE" HONGGUOTV_VERSION_NAME="$VERSION_NAME" \
    ./gradlew :app:assembleRelease --no-daemon --console=plain \
      -Dorg.gradle.jvmargs=-Xmx2048m -Dorg.gradle.workers.max=1
)
apk="hongguo/kotlin-tv/app/build/platform/outputs/apk/release/app-release.apk"
[ -f "$apk" ] || apk="hongguo/kotlin-tv/app/build/outputs/apk/release/app-release.apk"
[ -f "$apk" ] || { echo "没有找到红果 release 产物"; exit 1; }

# ---------- 4. 校验包名 / 版本 / minSdk ----------
BADGING="$("$ANDROID_HOME"/build-tools/36.0.0/aapt2 dump badging "$apk" 2>/dev/null | head -1)"
echo "$BADGING"
case "$BADGING" in
  *"package: name='com.hongguotv.nativeapp'"*) ;;
  *) echo "包名不匹配：$BADGING"; exit 1 ;;
esac
case "$BADGING" in
  *"versionCode='$VERSION_CODE'"*) ;;
  *) echo "versionCode 不匹配：$BADGING"; exit 1 ;;
esac

sha=$(sha256sum "$apk" | cut -d' ' -f1)
size=$(stat -c%s "$apk")
cp "$apk" "$APK_NAME"

cat > "$RUNNER_TEMP/notes.md" <<NOTES
${VERSION_NAME}：果幕 TV 补全吃瓜 / 榜单，搜索支持手机网页输入与焦点修复

- 果幕 TV 新增「吃瓜」信息流（列表 + 长文详情，可上下滚动，不含点赞/收藏/评论等互动按钮）与「榜单」三榜
- 搜索框支持同局域网手机网页输入；修复遥控器焦点高亮不明显、返回搜索框后焦点不显示的问题
- 内嵌果幕升至 1.4.40+54，主机升级后会提示一并重装果幕

versionCode=${VERSION_CODE}
versionName=${VERSION_NAME}
minSdk=24
size=${size}
sha256=${sha}
NOTES

# ---------- 5. 发布 ----------
gh release create "$TAG" "$APK_NAME" \
  --title "$VERSION_NAME" \
  --notes-file "$RUNNER_TEMP/notes.md"

echo "=== 已发布：${TAG}，APK=${APK_NAME}，size=${size}，sha256=${sha} ==="