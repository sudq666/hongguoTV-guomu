// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

// TV 界面的公共颜色及背景样式；调整公共外观时优先查看此处。

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable

/**
 * Shared native colors and shapes.
 *
 * 三套玻璃外观（暗夜玻璃 / 亮景玻璃 / 渐变极简）共用一套绘制逻辑：
 * 背景由 TvBackdrop 画壁纸，面板和卡片用半透明色叠在上面；
 * 壁纸透明度只影响面板 alpha，不做实时高斯模糊，保证盒子上不掉帧。
 */
object TvStyle {
    data class Palette(
        val id: String, val label: String, val background: Int, val surface: Int,
        val raised: Int, val accent: Int, val text: Int, val muted: Int, val outline: Int,
        val wallpaper: String,
    )
    private fun palette(id: String, label: String, wallpaper: String, vararg colors: String) =
        colors.map { Color.parseColor(it) }.let {
            Palette(id, label, it[0], it[1], it[2], it[3], it[4], it[5], it[6], wallpaper)
        }

    val themes = listOf(
        palette("night", "暗夜玻璃", "night", "#0B0D12", "#141922", "#1D2430", "#FF705F", "#F3F4F6", "#A9B2BF", "#39404D"),
        palette("bright", "亮景玻璃", "lake", "#101A1B", "#1A2A2B", "#243839", "#3ECFC0", "#F2FBFA", "#AEC6C4", "#3E5A5B"),
        palette("gradient", "渐变极简", "gradient", "#111426", "#1A1E36", "#252B4A", "#FF7A45", "#F5F6FA", "#A7AEC7", "#3A3F63"),
    )

    /** 壁纸偏好：auto 表示跟随当前外观主题。 */
    private val wallpaperKeys = listOf("auto", "night", "lake", "gradient")
    private val wallpaperLabels = listOf("跟随外观主题", "内置夜景", "内置湖畔", "内置渐变")

    var current: Palette = themes.first()
        private set

    /** 壁纸透明度：数值越大越通透（0 = 接近实心，100 = 最透）。 */
    var opacity: Int = 55
        private set

    /** 主题色覆盖；0 表示跟随当前外观主题的强调色。 */
    private var accentOverride: Int = 0
    private var wallpaperChoice: String = "auto"

    private fun prefs(context: Context) = context.getSharedPreferences("appearance", Context.MODE_PRIVATE)

    fun load(context: Context) {
        val p = prefs(context)
        val id = p.getString("theme", "night")
        current = themes.firstOrNull { it.id == id } ?: themes.first()
        opacity = p.getInt("opacity", 55).coerceIn(0, 100)
        accentOverride = p.getInt("accent", 0)
        wallpaperChoice = p.getString("wallpaper", "auto") ?: "auto"
        if (wallpaperChoice !in wallpaperKeys) wallpaperChoice = "auto"
    }

    fun select(context: Context, palette: Palette) {
        current = palette
        prefs(context).edit().putString("theme", palette.id).apply()
    }

    fun setOpacity(context: Context, value: Int) {
        opacity = value.coerceIn(0, 100)
        prefs(context).edit().putInt("opacity", opacity).apply()
    }

    fun setAccent(context: Context, color: Int?) {
        accentOverride = color ?: 0
        prefs(context).edit().putInt("accent", accentOverride).apply()
    }

    fun setWallpaper(context: Context, key: String) {
        wallpaperChoice = if (key in wallpaperKeys) key else "auto"
        prefs(context).edit().putString("wallpaper", wallpaperChoice).apply()
    }

    val wallpaperOptions: List<Pair<String, String>> get() = wallpaperKeys.zip(wallpaperLabels)
    fun wallpaperOptionIndex(): Int = wallpaperKeys.indexOf(wallpaperChoice).coerceAtLeast(0)
    fun wallpaperLabel(): String = wallpaperLabels[wallpaperOptionIndex()]

    /** 实际使用的壁纸：auto 时跟随外观主题。 */
    fun wallpaperKey(): String = if (wallpaperChoice == "auto") current.wallpaper else wallpaperChoice

    /** 壁纸可见度，配合面板 alpha 一起决定通透感。 */
    fun wallpaperVisibility(): Float = .55f + opacity / 100f * .45f

    /** 面板不透明度：透明度设得越高，面板越透。 */
    fun panelAlpha(): Float = .94f - opacity / 100f * .44f

    private fun veil(color: Int, alpha: Float): Int {
        val a = (Color.alpha(color) * alpha).toInt().coerceIn(0, 255)
        return Color.argb(a, Color.red(color), Color.green(color), Color.blue(color))
    }

    val background get() = current.background
    val surface get() = veil(current.surface, panelAlpha())
    val raised get() = veil(current.raised, panelAlpha())
    val accent get() = if (accentOverride != 0) accentOverride else current.accent
    val text get() = current.text
    val muted get() = current.muted
    val outline get() = current.outline
    const val POSTER_ASPECT = .7f

    /** 焦点底：主题色半透明实底，行、按钮、卡片统一用它。 */
    val accentFill get() = veil(accent, .26f)

    /** 「主题色」设置项的可选值。 */
    data class AccentChoice(val label: String, val color: Int?)
    val accentChoices = listOf(
        AccentChoice("跟随主题", null),
        AccentChoice("橙红", Color.parseColor("#FF705F")),
        AccentChoice("天蓝", Color.parseColor("#4A9EFF")),
        AccentChoice("青绿", Color.parseColor("#3ECFC0")),
        AccentChoice("翠绿", Color.parseColor("#6BD36B")),
        AccentChoice("紫罗兰", Color.parseColor("#A177FF")),
        AccentChoice("金色", Color.parseColor("#F2C14E")),
    )
    fun accentChoiceIndex(): Int = accentChoices.indexOfFirst {
        it.color == (if (accentOverride == 0) null else accentOverride)
    }.coerceAtLeast(0)
    fun accentLabel(): String = accentChoices[accentChoiceIndex()].label

    fun shape(context: Context, color: Int, border: Int = Color.TRANSPARENT, radius: Int = 10) =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = radius * context.resources.displayMetrics.density
            setStroke((2 * context.resources.displayMetrics.density).toInt(), border)
        }

    fun card(context: Context, focused: Boolean, selected: Boolean = false) =
        GradientDrawable().apply {
            setColor(if (focused) accentFill else if (selected) raised else surface)
            cornerRadius = 7 * context.resources.displayMetrics.density
            setStroke(maxOf(1, (2 * context.resources.displayMetrics.density).toInt()),
                if (focused) accent else Color.TRANSPARENT)
        }
}
