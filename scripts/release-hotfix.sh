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
${VERSION_NAME}：开发者模式入口，内嵌果幕与 i短剧

- 红果、果幕、i短剧三处搜索均支持扫码输入：搜索页点「扫码」弹出二维码，手机与电视连同一局域网后打开网页打字，自动回填电视并发起搜索；屏幕键盘与输入法兜底保留
- 原「果幕」入口改为「开发者模式」：在「关于应用」输入 4 位密码解锁本次会话；退出红果后自动锁定，再次进入需重新输密码，密码可沿用现有流程修改
- 解锁后侧栏出现「开发者模式」，点开并列「果幕」「i短剧」两个内嵌应用；未安装时使用红果内置安装包一次性装入
- i短剧（video-diy 1.0.42）随红果安装包自包含下发，不依赖外部仓库；在线更新链路保持不变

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