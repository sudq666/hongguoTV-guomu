import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    kotlin("android")
}

val legacyAudio = providers.gradleProperty("legacyAudio").map { it.toBooleanStrict() }.getOrElse(false)
if (!legacyAudio) layout.buildDirectory.set(file("build/platform"))

val signingProperties =
    Properties().apply {
        val config = rootProject.file("keystore.properties")
        if (config.exists()) config.inputStream().use { load(it) }
    }

// 私有发行线（自用）：仓库坐标和只读令牌放在不入库的 update.properties 里。
val updateProperties =
    Properties().apply {
        val config = rootProject.file("update.properties")
        if (config.exists()) config.inputStream().use { load(it) }
    }

fun updateValue(env: String, key: String): String =
    (System.getenv(env) ?: updateProperties.getProperty(key) ?: "").trim()

fun signingValue(env: String, key: String): String? =
    System.getenv(env) ?: signingProperties.getProperty(key)

android {
    namespace = "com.hongguotv.nativeapp"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.hongguotv.nativeapp"
        testInstrumentationRunner = "com.hongguotv.nativeapp.LivePlaybackInstrumentation"
        manifestPlaceholders["appLabel"] = "红果TV"
        minSdk = 21
        // 果幕 (com.guomu.huangguo) requires API 24, so the entry only ships on
        // platforms that can also install it.
        if (!legacyAudio) minSdk = 24
        buildConfigField("boolean", "LEGACY_AUDIO", legacyAudio.toString())
        buildConfigField("String", "UPDATE_REPO_OWNER", "\"${updateValue("HONGGUOTV_UPDATE_OWNER", "owner")}\"")
        buildConfigField("String", "UPDATE_REPO_NAME", "\"${updateValue("HONGGUOTV_UPDATE_REPO", "repo")}\"")
        buildConfigField("String", "UPDATE_REPO_TOKEN", "\"${updateValue("HONGGUOTV_UPDATE_TOKEN", "token")}\"")
        targetSdk = 36
        // Local delivery line: upstream update packages never replace this build.
        versionCode = System.getenv("HONGGUOTV_VERSION_CODE")?.toInt() ?: 260000015
        versionName = System.getenv("HONGGUOTV_VERSION_NAME") ?: "1.0.1"
    }
    // The 果幕 switch build carries no native payload, so one APK is enough.
    splits {
        abi {
            isEnable = false
            reset()
            include("armeabi-v7a", "arm64-v8a")
            isUniversalApk = true
        }
    }
    buildFeatures { buildConfig = true }
    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all {
            // API 21/22 cases run in the compatibility build; the platform APK cannot install there.
            if (!legacyAudio) it.systemProperty("robolectric.enabledSdks", (23..36).joinToString(","))
            it.systemProperty(
                "robolectric.dependency.repo.url",
                "https://repo.maven.apache.org/maven2",
            )
        }
    }
    signingConfigs {
        create("delivery") {
            storeFile = signingValue("HONGGUOTV_KEYSTORE", "storeFile")?.let { file(it) }
            storePassword = signingValue("HONGGUOTV_STORE_PASSWORD", "storePassword")
            keyAlias = signingValue("HONGGUOTV_KEY_ALIAS", "keyAlias")
            keyPassword = signingValue("HONGGUOTV_KEY_PASSWORD", "keyPassword")
        }
    }
    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug.20261114"
            manifestPlaceholders["appLabel"] = "红果TV"
        }
        getByName("release") {
            signingConfig = signingConfigs.getByName("delivery")
            isMinifyEnabled = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }
    packaging { resources.excludes += setOf("META-INF/versions/**", "META-INF/*.kotlin_module") }
}

kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
    testImplementation("org.robolectric:robolectric:4.14.1") {
        // API 23 tests use legacy graphics, without the cross-platform native renderer.
        exclude(group = "org.robolectric", module = "nativeruntime-dist-compat")
    }
    implementation("androidx.core:core:1.8.0")
    implementation("com.google.zxing:core:3.5.3")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    if (legacyAudio) implementation(project(":decoder-ffmpeg"))
    implementation(project(":core")) { exclude(group = "org.json") }
    // Keep host aligned with the Media3 version already verified on the TV box.
    implementation("androidx.media3:media3-exoplayer:1.9.2")
    implementation("androidx.media3:media3-exoplayer-hls:1.9.2")
    implementation("androidx.media3:media3-ui:1.9.2")
}


