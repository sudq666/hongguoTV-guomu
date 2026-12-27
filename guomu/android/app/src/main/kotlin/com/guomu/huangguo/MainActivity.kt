package com.guomu.huangguo

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.OrientationEventListener
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import io.flutter.plugin.common.EventChannel
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null
    private var pendingUpdatePath: String? = null
    private var articleRotation: OrientationEventListener? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        articleRotation?.disable()
        articleRotation = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.guomu.huangguo/tv")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTv" -> result.success(isTelevision())
                    "showIme" -> result.success(showSoftKeyboard())
                    else -> result.notImplemented()
                }
            }
        if (isTelevision()) {
            // The foreground window owns the wake lock on TV, so nothing here
            // depends on the phone wake-lock plugin staying connected.
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.guomu.huangguo/article_orientation")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    articleRotation?.disable()
                    articleRotation = object : OrientationEventListener(this@MainActivity) {
                        private var previous: String? = null

                        override fun onOrientationChanged(degrees: Int) {
                            val direction = when (degrees) {
                                in 0..25, in 335..359 -> "portrait"
                                in 65..115, in 245..295 -> "landscape"
                                else -> return
                            }
                            if (direction != previous) {
                                previous = direction
                                events.success(direction)
                            }
                        }
                    }.also { if (it.canDetectOrientation()) it.enable() }
                }

                override fun onCancel(arguments: Any?) {
                    articleRotation?.disable()
                    articleRotation = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.guomu.huangguo/update")
            .setMethodCallHandler { call, result ->
                if (call.method == "openUninstaller") {
                    try {
                        startActivity(Intent(Intent.ACTION_UNINSTALL_PACKAGE, Uri.parse("package:$packageName")))
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("uninstall_failed", "无法打开系统卸载页面", null)
                    }
                } else if (call.method != "installApk") {
                    result.notImplemented()
                } else {
                    try {
                        val file = File(call.argument<String>("path").orEmpty()).canonicalFile
                        val allowed = File(cacheDir, "guomu-updates").canonicalFile
                        if (file.parentFile != allowed || !file.isFile || file.extension != "apk") {
                            result.error("invalid_apk", "安装包不存在，请重新下载", null)
                        } else if (!hasMatchingSignature(file)) {
                            result.error("signature_mismatch", "旧版安装包使用了不同签名，无法覆盖安装。请保留需要的数据后一次性卸载旧版，再安装新版；从当前版本之后的更新可直接覆盖。", null)
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                            pendingUpdatePath = file.path
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success(true)
                        } else {
                            openInstaller(file)
                            result.success(true)
                        }
                    } catch (error: Exception) {
                        result.error("install_failed", "无法打开安装程序", null)
                    }
                }
            }
        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.guomu.huangguo/deeplink",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "getInitialLink") {
                    result.success(intent?.data?.toString())
                } else {
                    result.notImplemented()
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.guomu.huangguo/share",
        ).setMethodCallHandler { call, result ->
            if (call.method != "share") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val title = call.argument<String>("title").orEmpty()
            val text = call.argument<String>("text").orEmpty()
            val url = call.argument<String>("url").orEmpty()
            val shareText = listOf(title, text, url)
                .filter { it.isNotBlank() }
                .joinToString("\n")

            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TITLE, title)
                putExtra(Intent.EXTRA_TEXT, shareText)
            }
            startActivity(Intent.createChooser(intent, "分享到"))
            result.success(true)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.data?.toString()?.let { link ->
            deepLinkChannel?.invokeMethod("link", link)
        }
    }

    override fun onResume() {
        super.onResume()
        val path = pendingUpdatePath ?: return
        pendingUpdatePath = null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()) {
            try { openInstaller(File(path)) } catch (_: Exception) { }
        }
    }

    /**
     * A living-room device reports the television UI mode, declares the leanback
     * feature, or ships without a touchscreen. Anything else keeps the original
     * touch layout, so one package still serves both phone and TV.
     */
    private fun isTelevision(): Boolean {
        val mode = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        if (mode == Configuration.UI_MODE_TYPE_TELEVISION) return true
        if (packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) return true
        return !packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }

    /**
     * 电视盒子常常被系统判定为“已接硬件键盘”，于是 showSoftInput 直接返回 false，
     * 输入框获得焦点后按 OK 什么都不会发生。这里先用 showSoftInput，再用
     * toggleSoftInput(SHOW_FORCED) 强制弹出，返回设备是否存在可用输入法。
     */
    private fun showSoftKeyboard(): Boolean {
        val manager = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
            ?: return false
        if (manager.enabledInputMethodList.isEmpty()) return false
        val view = window.decorView
        if (manager.isActive) return true
        view.post {
            manager.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT)
            if (!manager.isActive) {
                @Suppress("DEPRECATION")
                manager.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0)
            }
        }
        return true
    }

    private fun openInstaller(file: File) {        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
        startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
    }

    @Suppress("DEPRECATION")
    private fun hasMatchingSignature(file: File): Boolean {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val current = packageManager.getPackageInfo(packageName, flags)
        val update = packageManager.getPackageArchiveInfo(file.path, flags) ?: return false
        if (update.packageName != packageName) return false
        val oldSigners = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) current.signingInfo?.apkContentsSigners else current.signatures
        val newSigners = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) update.signingInfo?.apkContentsSigners else update.signatures
        return oldSigners != null && newSigners != null && oldSigners.isNotEmpty() && oldSigners.all { old -> newSigners.any { next -> old.toByteArray().contentEquals(next.toByteArray()) } }
    }
}
