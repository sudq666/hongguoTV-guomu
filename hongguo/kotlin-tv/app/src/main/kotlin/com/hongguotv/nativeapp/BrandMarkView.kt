// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.view.View
import kotlin.math.min

/**
 * 侧栏顶部的红果标识：外层电视框 + 苹果轮廓 + 播放三角，只用描边、内部镂空。
 *
 * 不用 16:9 品牌长标 PNG：侧栏太窄，字标读不出来只剩一块暖色实心方块。
 * 颜色直接取主题色（accent → accent2 渐变），换主题色即时变色、不换图、不涨包体；
 * 「无色玻璃」档没有主题色，退回当前前景色。发光只画三层很淡的描边，不做霓虹。
 */
internal class BrandMarkView(context: Context) : View(context) {
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
    }

    private val shape = Path().apply {
        // 外层电视框：双层圆角矩形描边（外圈 + 内圈）。
        addRoundRect(2f, 2f, 98f, 90f, 12f, 12f, Path.Direction.CW)
        addRoundRect(8f, 8f, 92f, 84f, 8f, 8f, Path.Direction.CW)
        // 电视机底座：外框底正下方一条短横线。
        moveTo(30f, 95f)
        lineTo(70f, 95f)
        // 苹果本体：顶部中间下凹，左右两个圆弧肩。
        moveTo(50f, 30f)
        cubicTo(42f, 21f, 30f, 19f, 24f, 27f)
        cubicTo(15f, 38f, 16f, 60f, 26f, 76f)
        cubicTo(32f, 86f, 39f, 88f, 44f, 84f)
        cubicTo(48f, 81f, 52f, 81f, 56f, 84f)
        cubicTo(61f, 88f, 68f, 86f, 74f, 76f)
        cubicTo(84f, 60f, 85f, 38f, 76f, 27f)
        cubicTo(70f, 19f, 58f, 21f, 50f, 30f)
        close()
        // 叶柄。
        moveTo(53f, 26f)
        cubicTo(57f, 15f, 68f, 9f, 75f, 11f)
        cubicTo(76f, 20f, 66f, 28f, 53f, 26f)
        close()
        // 苹果里的播放三角。
        moveTo(45f, 48f)
        lineTo(45f, 66f)
        lineTo(60f, 57f)
        close()
    }

    init {
        isFocusable = false
        isClickable = false
        contentDescription = "红果TV"
        setPadding(dp(2), dp(2), dp(2), dp(2))
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    override fun onDraw(canvas: Canvas) {
        val usableWidth = (width - paddingLeft - paddingRight).toFloat()
        val usableHeight = (height - paddingTop - paddingBottom).toFloat()
        if (usableWidth <= 0f || usableHeight <= 0f) return
        val side = min(usableWidth, usableHeight)
        val glass = TvStyle.accent == Color.WHITE
        val start = if (glass) withAlpha(TvStyle.text, .80f) else TvStyle.accent
        val end = if (glass) withAlpha(TvStyle.text, .55f) else TvStyle.accent2

        canvas.save()
        canvas.translate(
            paddingLeft + (usableWidth - side) / 2f,
            paddingTop + (usableHeight - side) / 2f,
        )
        canvas.scale(side / 100f, side / 100f)

        pen.shader = LinearGradient(
            0f, 0f, 100f, 100f, intArrayOf(start, end), null, Shader.TileMode.CLAMP,
        )
        val outline = side * 0.028f
        // 三层描边叠出柔和光晕，比霓虹弱很多。
        for ((widthFactor, alpha) in listOf(3.6f to 12, 2.1f to 20, 1f to 255)) {
            pen.strokeWidth = outline * widthFactor
            pen.alpha = alpha
            canvas.drawPath(shape, pen)
        }
        pen.alpha = 255
        canvas.restore()
    }

    private fun withAlpha(color: Int, factor: Float) = Color.argb(
        (Color.alpha(color) * factor).toInt().coerceIn(0, 255),
        Color.red(color),
        Color.green(color),
        Color.blue(color),
    )
}
