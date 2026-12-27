# 红果TV + 果幕（自用私有发行线）

个人自用的合并包：电视端宿主是「红果TV」（`com.hongguotv.nativeapp`），里面带一个**开关**（可设置/修改 4 位 PIN），开关开着才出现「果幕」入口；果幕（`com.guomu.huangguo`）的安装包内置在宿主 `assets/guomu.apk` 里，电视桌面上始终只有一个图标。

改动都在协议允许的个人使用范围内：果幕业务逻辑一行没改，只做遥控器适配（TV 根页面、详情页、播放页、搜索页按键、SurfaceView 硬解输出）、闪退硬化，以及宿主侧的开关/密码/内置安装包。

## 目录

- `hongguo/` 红果TV 宿主（Kotlin，`kotlin-tv` 多模块 Gradle 工程）
- `guomu/` 果幕（Flutter 客户端，TV 适配版）
- `scripts/build-all.ps1` 一键出单包

## 出包（Windows）

前置：

- JDK 17、Android SDK（build-tools 36）、Flutter 3.47.x
- 签名：`hongguo/kotlin-tv/keystore.properties` + 对应的 keystore（不入库）
- 更新源：`hongguo/kotlin-tv/update.properties`（不入库）

```powershell
pwsh -File scripts/build-all.ps1
```

脚本顺序：果幕 `flutter build apk --release --target-platform android-arm,android-arm64` → 把产物复制成 `hongguo/kotlin-tv/app/src/main/assets/guomu.apk` → 红果 `gradlew :app:assembleRelease`，成品在
`hongguo/kotlin-tv/app/build/platform/outputs/apk/release/app-release.apk`。

## 版本号约定

- 红果：`versionCode` / `versionName` 在 `hongguo/kotlin-tv/app/build.gradle.kts` 的 `defaultConfig` 里，发行线用 `26000xxxx` 号段（上游官方号段之外，方便区分）。
- 果幕：`guomu/pubspec.yaml` 的 `version: 1.4.40+N`，`N` 即 versionCode。

## 更新流程（本机自用）

1. 红果设置 →「检查更新」：读本私有仓库最新 Release，标签末段数字即 versionCode；说明里必须带一行 `sha256=<64 位十六进制>`，下载后按这个值校验再交给系统安装器。
2. 果幕不单独检查更新。宿主内置包比已装新时，设置页「果幕」分组会显示「主机内置了更新的一版」，按「安装 / 更新果幕」覆盖安装即可，设置与记录都保留。

## 注意

- 本仓库是私有仓库，别公开：`update.properties` 里的令牌是只读 PAT，虽然不入库，但打包进 APK 后仍可被提取，所以成品 APK 也只给自己用。
- 交付签名是本地自签（`CN=Guomu TV Merge`），与上游作者签名不同，官方 APK 无法覆盖安装；要跟进上游需按上面的流程重新出包。
