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
 * Local switch for the separately installed 果幕 app.
 *
 * 红果 stays the host: the preference defaults to false, only a correct PIN can
 * turn the entry on, and a plain off switch turns it back off. When the entry is
 * on and 果幕 is installed, the rail item starts that app with its own launcher
 * intent, so 果幕 keeps running exactly as it does standalone.
 */
internal object GuomuAccess {
    private const val PREFS = "guomu_tv_settings"
    private const val KEY_ENABLED = "guomu_enabled"
    private const val KEY_PIN = "guomu_pin_digest"
    private const val KEY_PROMPTED_CODE = "guomu_prompted_bundled_code"
    private const val SALT = "guomu-tv:pin:v2:"
    private const val TAG = "GuomuAccess"

    const val PIN_LENGTH = 4

    /** The 果幕 package name; kept identical to the official build. */
    const val PACKAGE = "com.guomu.huangguo"

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLED, false)

    fun setEnabled(context: Context, enabled: Boolean): Boolean =
        prefs(context).edit().putBoolean(KEY_ENABLED, enabled).commit()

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
     * 果幕没有桌面图标，且宿主 targetSdk 已进入包可见性时代，所以一律用
     * getPackageInfo 判断是否安装（清单里已用 <queries> 声明了这个包名）。
     */
    fun installedVersionName(context: Context): String? = runCatching {
        if (Build.VERSION.SDK_INT >= 33) {
            context.packageManager.getPackageInfo(
                PACKAGE,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(PACKAGE, 0)
        }.versionName
    }.getOrNull()

    fun isInstalled(context: Context): Boolean = installedVersionName(context) != null

    /** 已装果幕的 versionCode，用于和宿主内置的那份比较、判断是否需要更新。 */
    fun installedVersionCode(context: Context): Long? = runCatching {
        val info = if (Build.VERSION.SDK_INT >= 33) {
            context.packageManager.getPackageInfo(PACKAGE, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(PACKAGE, 0)
        }
        @Suppress("DEPRECATION")
        info.versionCode.toLong()
    }.getOrNull()

    /** 内置包比已装的更新（或尚未安装）时为 true。 */
    fun needsInstall(context: Context): Boolean {
        val bundled = GuomuInstall.bundledVersionCode(context) ?: return false
        val installed = installedVersionCode(context) ?: return true
        return bundled > installed
    }

    /**
     * 宿主在线更新后，内置的果幕也跟着换了新版本，但系统只装宿主、不会动果幕。
     * 这里记住"已经就某个内置版本提醒过"，同一个内置版本不再重复打扰。
     */
    fun promptedBundledCode(context: Context): Long =
        prefs(context).getLong(KEY_PROMPTED_CODE, -1L)

    fun markPromptedBundledCode(context: Context, code: Long) {
        prefs(context).edit().putLong(KEY_PROMPTED_CODE, code).commit()
    }

    enum class Launch { LAUNCHED, DISABLED, NOT_INSTALLED, FAILED }

    /** Enabled state is re-checked here, not only when the rail was drawn. */
    fun open(context: Context): Launch {
        if (!isEnabled(context)) return Launch.DISABLED
        if (!isInstalled(context)) return Launch.NOT_INSTALLED
        val manager = context.packageManager
        // 先走常规启动入口（用户自行装过带图标的版本），再走显式组件（内置版）。
        val explicit = Intent()
            .setComponent(ComponentName(PACKAGE, "$PACKAGE.MainActivity"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val candidates = listOfNotNull(
            manager.getLaunchIntentForPackage(PACKAGE)?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            explicit,
        )
        for (intent in candidates) {
            try {
                context.startActivity(intent)
                return Launch.LAUNCHED
            } catch (error: Exception) {
                Log.w(TAG, "果幕启动失败（${intent.component}）", error)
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
