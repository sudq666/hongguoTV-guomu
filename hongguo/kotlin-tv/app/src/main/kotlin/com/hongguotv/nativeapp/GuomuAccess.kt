package com.hongguotv.nativeapp

import android.app.Activity
import android.app.AlertDialog
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.util.Log
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import java.security.MessageDigest

/**
 * 开发者模式本地门禁：一个密码解锁本次会话，里面并列果幕、i短剧两个内嵌应用。
 *
 * 解锁状态只留在内存里：退出红果后默认关闭，重新打开需要再到「关于应用」输密码。
 * 密码摘要持久化，可按现有流程修改；内嵌包的安装/启动由 [GuomuInstall] 与
 * [EmbeddedApp] 描述共同决定。
 */
internal object GuomuAccess {
    private const val PREFS = "guomu_tv_settings"
    private const val KEY_PIN = "guomu_pin_digest"
    private const val KEY_PROMPTED_CODE = "guomu_prompted_bundled_code"
    private const val SALT = "guomu-tv:pin:v2:"
    private const val TAG = "GuomuAccess"

    const val PIN_LENGTH = 4

    /** 会话级解锁态：进程退出即清零，不写进 prefs。 */
    @Volatile
    private var unlocked = false

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** 本次会话是否已解锁开发者模式（未持久化）。 */
    fun isEnabled(context: Context): Boolean = unlocked

    /** 解锁 / 锁定本次会话。 */
    fun setEnabled(context: Context, enabled: Boolean) {
        unlocked = enabled
    }

    fun hasPin(context: Context): Boolean =
        !prefs(context).getString(KEY_PIN, null).isNullOrBlank()

    fun verifyPin(context: Context, pin: String): Boolean {
        if (!isValidPin(pin)) return false
        val stored = prefs(context).getString(KEY_PIN, null) ?: return false
        val expected = decode(stored) ?: return false
        return MessageDigest.isEqual(digest(pin), expected)
    }

    /** Stores only a salted digest; the four digits are never persisted. */
    fun setPin(context: Context, pin: String): Boolean {
        if (!isValidPin(pin)) return false
        return prefs(context).edit().putString(KEY_PIN, encode(digest(pin))).commit()
    }

    fun clearPin(context: Context) {
        prefs(context).edit().remove(KEY_PIN).commit()
    }

    fun isValidPin(pin: String): Boolean = pin.length == PIN_LENGTH && pin.all { it in '0'..'9' }

    /**
     * 内嵌包没有桌面图标，宿主 targetSdk 已进入包可见性时代，所以一律用
     * getPackageInfo 判断是否安装（清单 <queries> 已声明对应包名）。
     */
    fun installedVersionName(context: Context, app: EmbeddedApp): String? = runCatching {
        if (Build.VERSION.SDK_INT >= 33) {
            context.packageManager.getPackageInfo(
                app.packageName,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(app.packageName, 0)
        }.versionName
    }.getOrNull()

    fun isInstalled(context: Context, app: EmbeddedApp): Boolean =
        installedVersionName(context, app) != null

    /** 已装内嵌包的 versionCode，用于和宿主内置的那份比较、判断是否需要更新。 */
    fun installedVersionCode(context: Context, app: EmbeddedApp): Long? = runCatching {
        val info = if (Build.VERSION.SDK_INT >= 33) {
            context.packageManager.getPackageInfo(app.packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(app.packageName, 0)
        }
        @Suppress("DEPRECATION")
        info.versionCode.toLong()
    }.getOrNull()

    /** 内置包比已装的更新（或尚未安装）时为 true。 */
    fun needsInstall(context: Context, app: EmbeddedApp): Boolean {
        val bundled = GuomuInstall.bundledVersionCode(context, app.asset) ?: return false
        val installed = installedVersionCode(context, app) ?: return true
        return bundled > installed
    }

    /**
     * 宿主在线更新后，内置的内嵌包也跟着换了新版本，但系统只装宿主、不会动它。
     * 这里记住"已经就某个内置版本提醒过"，同一个内置版本不再重复打扰。
     */
    fun promptedBundledCode(context: Context): Long =
        prefs(context).getLong(KEY_PROMPTED_CODE, -1L)

    fun markPromptedBundledCode(context: Context, code: Long) {
        prefs(context).edit().putLong(KEY_PROMPTED_CODE, code).commit()
    }

    enum class Launch { LAUNCHED, DISABLED, NOT_INSTALLED, FAILED }

    /** Enabled state is re-checked here, not only when the rail was drawn. */
    fun open(context: Context, app: EmbeddedApp): Launch {
        if (!isEnabled(context)) return Launch.DISABLED
        if (!isInstalled(context, app)) return Launch.NOT_INSTALLED
        val manager = context.packageManager
        // 优先走内置指定的显式组件（确保 i短剧 落到 TV 入口 TvActivity，而不是手机 MainActivity）；
        // 显式组件失败时再回退系统 launcher 意图。
        val explicit = app.activity?.let {
            Intent().setComponent(ComponentName(app.packageName, it))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val candidates = listOfNotNull(
            explicit,
            manager.getLaunchIntentForPackage(app.packageName)?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        for (intent in candidates) {
            try {
                context.startActivity(intent)
                return Launch.LAUNCHED
            } catch (error: Exception) {
                Log.w(TAG, "${app.label} 启动失败（${intent.component}）", error)
            }
        }
        return Launch.FAILED
    }

    private fun digest(pin: String): ByteArray =
        MessageDigest.getInstance("SHA-256").digest((SALT + pin).toByteArray(Charsets.UTF_8))

    private fun encode(bytes: ByteArray): String =
        bytes.joinToString("") { "%02x".format(it) }

    private fun decode(hex: String): ByteArray? {
        if (hex.length != 64) return null
        return runCatching {
            ByteArray(hex.length / 2) { index ->
                hex.substring(index * 2, index * 2 + 2).toInt(16).toByte()
            }
        }.getOrNull()
    }
}

/**
 * Remote-friendly numeric pad.
 *
 * [validator] null means "collect a new PIN"; otherwise four entered digits are
 * verified on the spot and a mismatch clears the field without invoking
 * [onAccept]. Any cancel path leaves the caller's state untouched.
 */
internal object GuomuPinDialog {
    fun show(
        activity: Activity,
        title: String,
        subtitle: String,
        hint: String = "使用方向键选择数字，OK 键输入",
        validator: ((String) -> Boolean)? = null,
        onAccept: (String) -> Unit,
        onCancel: () -> Unit = {},
    ) {
        val density = activity.resources.displayMetrics.density
        fun dp(value: Number) = (value.toFloat() * density).toInt()
        fun ink(value: String, size: Float, color: Int = TvStyle.text) =
            TextView(activity).apply {
                text = value
                textSize = size
                setTextColor(color)
                includeFontPadding = false
            }

        val panel = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(26), dp(24), dp(26), dp(22))
            minimumWidth = dp(322)
            background = TvStyle.modal(activity, radius = 14)
        }

        panel.addView(ink(title, 21f).apply {
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER_HORIZONTAL
        })
        panel.addView(ink(subtitle, 13.5f, TvStyle.muted).apply {
            gravity = Gravity.CENTER_HORIZONTAL
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(7) })

        val dotsRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val dots = List(GuomuAccess.PIN_LENGTH) {
            TextView(activity).apply {
                gravity = Gravity.CENTER
                textSize = 17f
                setTextColor(TvStyle.text)
                background = TvStyle.shape(activity, TvStyle.raised, TvStyle.outline, radius = 9)
            }
        }
        dots.forEach { dotsRow.addView(it, LinearLayout.LayoutParams(dp(42), dp(46)).apply {
            leftMargin = dp(5)
            rightMargin = dp(5)
        }) }
        panel.addView(dotsRow, LinearLayout.LayoutParams(-1, -2).apply {
            topMargin = dp(17)
            bottomMargin = dp(9)
        })

        val feedback = ink(hint, 12f, TvStyle.muted).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            minHeight = dp(24)
        }
        panel.addView(feedback, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(10) })

        var pin = ""
        fun paintDots() {
            dots.forEachIndexed { index, dot -> dot.text = if (index < pin.length) "●" else "" }
        }
        fun restoreHint() {
            if (feedback.text.toString() != hint) {
                feedback.text = hint
                feedback.setTextColor(TvStyle.muted)
            }
        }

        lateinit var dialog: AlertDialog
        var accepted = false
        fun submitIfComplete() {
            if (pin.length != GuomuAccess.PIN_LENGTH) return
            if (validator == null || validator(pin)) {
                accepted = true
                dialog.dismiss()
                onAccept(pin)
            } else {
                pin = ""
                paintDots()
                feedback.text = "密码不正确，请重新输入"
                feedback.setTextColor(TvStyle.danger)
            }
        }
        fun appendDigit(digit: Char) {
            if (pin.length >= GuomuAccess.PIN_LENGTH) return
            restoreHint()
            pin += digit
            paintDots()
            submitIfComplete()
        }
        fun eraseDigit() {
            if (pin.isEmpty()) return
            pin = pin.dropLast(1)
            paintDots()
        }

        val grid = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        fun key(label: String, color: Int = TvStyle.text, action: () -> Unit): TextView =
            ink(label, 18f, color).apply {
                gravity = Gravity.CENTER
                isFocusable = true
                isFocusableInTouchMode = false
                isClickable = true
                contentDescription = if (label.all { it.isDigit() }) "数字 $label" else label
                background = TvStyle.shape(activity, TvStyle.raised, TvStyle.outline, radius = 10)
                setOnFocusChangeListener { view, focused ->
                    val keyView = view as TextView
                    keyView.background = if (focused) TvStyle.focus(activity, 10)
                        else TvStyle.shape(activity, TvStyle.raised, TvStyle.outline, radius = 10)
                    keyView.setTextColor(if (focused) TvStyle.onAccent else color)
                    keyView.invalidate()
                }
                setOnClickListener { action() }
            }

        val rows = listOf(
            listOf("1", "2", "3"),
            listOf("4", "5", "6"),
            listOf("7", "8", "9"),
            listOf("取消", "0", "删除"),
        )
        val keys = mutableListOf<TextView>()
        rows.forEach { labels ->
            val line = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            labels.forEach { label ->
                val color = when (label) {
                    "取消" -> TvStyle.muted
                    "删除" -> TvStyle.danger
                    else -> TvStyle.text
                }
                val view = key(label, color) {
                    when (label) {
                        "取消" -> dialog.cancel()
                        "删除" -> eraseDigit()
                        else -> appendDigit(label[0])
                    }
                }
                keys += view
                line.addView(view, LinearLayout.LayoutParams(0, dp(46), 1f).apply {
                    leftMargin = dp(3)
                    rightMargin = dp(3)
                    topMargin = dp(3)
                    bottomMargin = dp(3)
                })
            }
            grid.addView(line, LinearLayout.LayoutParams(-1, -2))
        }
        panel.addView(grid, LinearLayout.LayoutParams(-1, -2))

        dialog = AlertDialog.Builder(activity).setView(panel).setCancelable(true).create()
        dialog.setCanceledOnTouchOutside(false)
        dialog.setOnCancelListener { if (!accepted) onCancel() }
        dialog.setOnKeyListener { _, keyCode, event ->
            if (event.action != KeyEvent.ACTION_DOWN || event.repeatCount > 0) return@setOnKeyListener false
            when (keyCode) {
                in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 ->
                    appendDigit(('0' + (keyCode - KeyEvent.KEYCODE_0)))
                in KeyEvent.KEYCODE_NUMPAD_0..KeyEvent.KEYCODE_NUMPAD_9 ->
                    appendDigit(('0' + (keyCode - KeyEvent.KEYCODE_NUMPAD_0)))
                KeyEvent.KEYCODE_DEL, KeyEvent.KEYCODE_FORWARD_DEL -> eraseDigit()
                else -> return@setOnKeyListener false
            }
            true
        }
        dialog.show()
        TvVisual.styleAlertDialog(dialog)
        // AlertDialog has its own window. Applying immersive mode only to the
        // activity leaves the status bar visible above this PIN pad on TV.
        dialog.window?.apply {
            addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN)
            addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            decorView.systemUiVisibility =
                View.SYSTEM_UI_FLAG_FULLSCREEN or
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        }
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        keys.firstOrNull()?.post { if (dialog.isShowing) keys.first().requestFocus() }
    }
}
