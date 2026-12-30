package com.hongguotv.nativeapp

import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import androidx.core.content.FileProvider
import java.io.File

/**
 * 内嵌安装包随红果一起下发（果幕、i短剧各一份）。
 *
 * APK 内置在 assets 里，不随安装立即展开：第一次用到才解到缓存目录交给系统安装器，
 * 平时不多占一份空间，也不必让用户自己拷文件。装好后由宿主用显式组件唤起，
 * 内嵌包本身不带桌面图标，电视桌面上始终只有一个「红果TV」。
 */
internal object GuomuInstall {
    private const val TAG = "GuomuInstall"

    enum class Action { OPENED_INSTALLER, NEED_PERMISSION, MISSING_ASSET, FAILED }

    private fun stagingDir(context: Context): File =
        File(context.cacheDir, "updates").apply { mkdirs() }

    private fun archiveInfo(context: Context, file: File): PackageInfo? = runCatching {
        context.packageManager.getPackageArchiveInfo(file.path, 0)
    }.getOrNull()

    fun bundledVersionName(context: Context, asset: String): String? =
        bundledApk(context, asset)?.let { archiveInfo(context, it)?.versionName }

    fun bundledVersionCode(context: Context, asset: String): Long? = bundledApk(context, asset)?.let {
        @Suppress("DEPRECATION")
        archiveInfo(context, it)?.versionCode?.toLong()
    }

    /**
     * 解包是幂等的：缓存文件还在、还是合法 APK、且宿主版本没变，就直接复用。
     */
    fun bundledApk(context: Context, asset: String): File? {
        val directory = stagingDir(context)
        val target = File(directory, asset)
        val stamp = File(directory, "stamp-$asset")
        val hostStamp = runCatching {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0).versionCode.toString()
        }.getOrDefault("")
        val cached = target.isFile && target.length() > 0 && archiveInfo(context, target) != null
        if (cached && stamp.isFile && stamp.readText().trim() == hostStamp) return target
        return try {
            context.assets.open(asset).use { input ->
                target.outputStream().use { output -> input.copyTo(output, 1 shl 20) }
            }
            stamp.writeText(hostStamp)
            if (archiveInfo(context, target) == null) {
                Log.w(TAG, "内置安装包 $asset 校验失败")
                null
            } else {
                target
            }
        } catch (error: Exception) {
            Log.w(TAG, "内置安装包 $asset 解包失败", error)
            if (cached) target else null
        }
    }

    /** 把内置安装包交给系统安装器；返回结果只用于给用户一句提示。 */
    fun install(activity: Activity, asset: String): Action {
        val apk = bundledApk(activity, asset) ?: return Action.MISSING_ASSET
        if (Build.VERSION.SDK_INT >= 26 && !activity.packageManager.canRequestPackageInstalls()) {
            val opened = runCatching {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}"),
                    ),
                )
            }.isSuccess
            if (opened) return Action.NEED_PERMISSION
        }
        val uri = runCatching {
            FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
        }.getOrNull() ?: return Action.FAILED
        val view = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (runCatching { activity.startActivity(view) }.isSuccess) return Action.OPENED_INSTALLER
        if (Build.VERSION.SDK_INT >= 24) {
            val submitted = runCatching { submitSession(activity, apk) }.isSuccess
            if (submitted) return Action.OPENED_INSTALLER
        }
        return Action.FAILED
    }

    /** 没有可用安装器组件时的兜底：直接走系统安装会话。 */
    private fun submitSession(context: Context, apk: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setSize(apk.length())
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("base.apk", 0, apk.length()).use { output ->
                    apk.inputStream().use { it.copyTo(output) }
                    session.fsync(output)
                }
                val callback = Intent(context, GuomuInstallResultActivity::class.java)
                    .putExtra(PackageInstaller.EXTRA_SESSION_ID, id)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val pending = PendingIntent.getActivity(context, id, callback, flags)
                session.commit(pending.intentSender)
            }
        } catch (error: Exception) {
            runCatching { installer.abandonSession(id) }
            throw error
        }
    }
}

/** 只给系统安装会话回调使用，不对外导出。 */
class GuomuInstallResultActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val confirmation = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            val opened = confirmation != null && runCatching { startActivity(confirmation) }.isSuccess
            if (!opened) {
                Toast.makeText(this, "系统安装会话无法打开确认页，请重试", Toast.LENGTH_LONG).show()
            }
        } else if (status != PackageInstaller.STATUS_SUCCESS) {
            Toast.makeText(this, installResultText(status), Toast.LENGTH_LONG).show()
        }
        finish()
    }
}

private fun installResultText(status: Int): String = when (status) {
    PackageInstaller.STATUS_FAILURE_ABORTED -> "内嵌应用安装已取消"
    PackageInstaller.STATUS_FAILURE_BLOCKED -> "系统阻止安装内嵌应用，请允许红果TV安装未知应用"
    PackageInstaller.STATUS_FAILURE_STORAGE -> "存储空间不足，无法安装内嵌应用"
    PackageInstaller.STATUS_FAILURE_CONFLICT -> "内嵌应用与已安装版本冲突，请先卸载旧版再试"
    else -> "内嵌应用安装未完成（状态 $status）"
}
