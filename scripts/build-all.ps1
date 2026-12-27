# 一键出单包：果幕 → 内嵌进红果 → 红果 release APK
# 用法：pwsh -File scripts/build-all.ps1 [-Flutter <flutter.bat>] [-AndroidSdk <path>] [-Jdk <path>]
param(
    [string]$Flutter = "C:\hp-tv-build\flutter\bin\flutter.bat",
    [string]$AndroidSdk = "C:\hp-tv-build\android-sdk",
    [string]$Jdk = "C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot"
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$guomu = Join-Path $repo "guomu"
$hongguo = Join-Path $repo "hongguo"
$asset = Join-Path $hongguo "kotlin-tv\app\src\main\assets\guomu.apk"

Write-Host "[1/3] 构建果幕 …"
Push-Location $guomu
& $Flutter build apk --release --target-platform android-arm,android-arm64
if ($LASTEXITCODE -ne 0) { throw "果幕构建失败" }
Pop-Location

Write-Host "[2/3] 把果幕安装包内嵌进红果 …"
Copy-Item (Join-Path $guomu "build\app\outputs\flutter-apk\app-release.apk") $asset -Force

Write-Host "[3/3] 构建红果TV …"
$env:JAVA_HOME = $Jdk
$env:ANDROID_HOME = $AndroidSdk
$env:ANDROID_SDK_ROOT = $AndroidSdk
Push-Location (Join-Path $hongguo "kotlin-tv")
& .\gradlew.bat :app:assembleRelease --console=plain
if ($LASTEXITCODE -ne 0) { throw "红果构建失败" }
Pop-Location

$apk = Join-Path $hongguo "kotlin-tv\app\build\platform\outputs\apk\release\app-release.apk"
Write-Host ""
Write-Host "成品：$apk"
Write-Host ("大小：{0:N2} MB" -f ((Get-Item $apk).Length / 1MB))
Write-Host ("SHA256：{0}" -f (Get-FileHash $apk -Algorithm SHA256).Hash)
