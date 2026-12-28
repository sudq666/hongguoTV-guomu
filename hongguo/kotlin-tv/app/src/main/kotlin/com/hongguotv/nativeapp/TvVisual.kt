// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import android.app.AlertDialog
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.*
import android.graphics.drawable.Drawable
import android.text.TextUtils
import android.view.View
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView

/** Shared visual language for browsing pages, modal panels and playback controls. */
internal object TvVisual {
    val accent get() = TvStyle.accent
    val value get() = TvStyle.muted
    val primary get() = TvStyle.text

    /** 焦点落在主题色渐变上时，字要翻成深墨（StarScout 的 #04121a）。 */
    val focusedValue get() = TvStyle.onAccent

    fun panel(context: Context, modal: Boolean = false): Drawable =
        if (modal) TvStyle.modal(context, 14) else TvStyle.glass(context, 14)

    fun styleAlertDialog(dialog: AlertDialog) {
        val context = dialog.context
        dialog.findViewById<TextView>(android.R.id.message)?.setTextColor(TvStyle.text)
        val titleId = context.resources.getIdentifier("alertTitle", "id", "android")
        if (titleId != 0) dialog.findViewById<TextView>(titleId)?.setTextColor(TvStyle.text)
        // 焦点按钮：跟随当前主题色渐变实底 + 深墨字；未聚焦用面板强态。焦点色随主题联动，
        // 不再写死浅蓝灰。
        val focused = TvStyle.focus(context, 10)
        val idle = TvStyle.shape(context, TvStyle.raised, TvStyle.outline, 10)
        val buttonText = ColorStateList(
            arrayOf(intArrayOf(android.R.attr.state_focused), intArrayOf()),
            intArrayOf(TvStyle.onAccent, TvStyle.text),
        )
        for (which in listOf(AlertDialog.BUTTON_POSITIVE, AlertDialog.BUTTON_NEGATIVE, AlertDialog.BUTTON_NEUTRAL)) {
            dialog.getButton(which)?.apply {
                setTextColor(buttonText)
                background = if (hasFocus()) focused else idle
                setOnFocusChangeListener { view, _ ->
                    view.background = if (view.hasFocus()) focused else idle
                }
            }
        }
        dialog.window?.setBackgroundDrawable(panel(context, modal = true))
        // Some TV frameworks draw their own opaque panels over the window background.
        fun frameworkPanel(name: String): View? {
            val id = context.resources.getIdentifier(name, "id", "android")
            return if (id == 0) null else dialog.findViewById(id)
        }
        frameworkPanel("parentPanel")?.apply {
            background = panel(context, modal = true)
            for (part in listOf("topPanel", "contentPanel", "customPanel", "buttonPanel")) {
                frameworkPanel(part)?.background = null
            }
        }
        // 底部按钮之间留出固定横向间距，避免两块焦点/底色紧贴粘连成一片。
        (frameworkPanel("buttonPanel") as? LinearLayout)?.let { buttonPanel ->
            val m = (6f * buttonPanel.resources.displayMetrics.density).toInt()
            repeat(buttonPanel.childCount) { i ->
                val child = buttonPanel.getChildAt(i)
                val lp = (child.layoutParams as? LinearLayout.LayoutParams)
                    ?: LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    )
                lp.leftMargin = m
                lp.rightMargin = m
                child.layoutParams = lp
            }
        }
        dialog.window?.setDimAmount(.6f)
    }

    /** 设置行/侧栏分类：焦点 = 主题色渐变实底；选中但未聚焦 = 面板强态。 */
    fun row(context: Context, focused: Boolean, selected: Boolean = false, category: Boolean = false): Drawable =
        when {
            focused -> TvStyle.focus(context, 10)
            selected -> TvStyle.shape(context, TvStyle.raised, TvStyle.outline, radius = 10)
            category -> TvStyle.shape(context, Color.TRANSPARENT, Color.TRANSPARENT, radius = 10)
            else -> TvStyle.shape(context, TvStyle.surface, TvStyle.outline, radius = 10)
        }

    fun tab(context: Context, focused: Boolean, selected: Boolean): Drawable =
        if (focused) TvStyle.focus(context, 10) else TvStyle.shape(
            context,
            if (selected) TvStyle.raised else Color.TRANSPARENT,
            if (selected) TvStyle.outline else Color.TRANSPARENT,
            radius = 10)

    /** 窗口最底层：壁纸 + 压暗层，供根容器使用。 */
    fun backdrop(context: Context): Drawable = TvBackdrop(context)

}

/** Keeps the complete label as accessible text; draws label and current value separately. */
internal class SettingsValueView(context: Context) : TextView(context) {
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG)
    init { setSingleLine(true) }
    override fun onDraw(canvas: Canvas) {
        val parts = text.toString().split("  ·  ", limit = 2)
        val right = parts.getOrNull(1) ?: "›"
        ink.typeface = typeface
        ink.textSize = textSize
        val available = (width - paddingLeft - paddingRight).toFloat().coerceAtLeast(0f)
        val valueText = TextUtils.ellipsize(right, android.text.TextPaint(ink), available * .45f, TextUtils.TruncateAt.END).toString()
        val valueWidth = ink.measureText(valueText)
        val gap = 18 * resources.displayMetrics.density
        val title = TextUtils.ellipsize(parts[0], android.text.TextPaint(ink),
            (available - valueWidth - gap).coerceAtLeast(0f), TextUtils.TruncateAt.END).toString()
        val baseline = height / 2f - (ink.fontMetrics.ascent + ink.fontMetrics.descent) / 2
        val focused = hasFocus()
        ink.color = if (focused) TvVisual.focusedValue else TvVisual.primary
        canvas.drawText(title, paddingLeft.toFloat(), baseline, ink)
        ink.color = if (focused) TvStyle.onAccent else TvVisual.value
        ink.alpha = if (focused) 190 else 255
        canvas.drawText(valueText, width - paddingRight - valueWidth, baseline, ink)
        ink.alpha = 255
    }
}

/** One focus target per settings row; this child only displays the boolean value. */
internal class SettingsSwitch(context: Context) : Switch(context) {
    var rowFocused: Boolean = false
        set(value) { field = value; invalidate() }
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG)
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val d = resources.displayMetrics.density
        setMeasuredDimension(resolveSize((54 * d).toInt(), widthMeasureSpec), resolveSize((30 * d).toInt(), heightMeasureSpec))
    }
    override fun onDraw(canvas: Canvas) {
        val d = resources.displayMetrics.density
        val h = minOf(height.toFloat(), 26 * d)
        val top = (height - h) / 2
        val inset = 2 * d
        val rect = RectF(inset, top + inset, width - inset, top + h - inset)
        ink.style = Paint.Style.FILL
        ink.color = if (isChecked) TvStyle.accent else TvStyle.outline
        canvas.drawRoundRect(rect, h / 2, h / 2, ink)
        val radius = h / 2 - 5 * d
        ink.color = Color.WHITE
        canvas.drawCircle(if (isChecked) width - h / 2 else h / 2, height / 2f, radius, ink)
    }
}
