// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

// TV 界面的公共颜色及背景样式；调整公共外观时优先查看此处。
// 主题色与背景完全对齐 StarScout TV：六套发光色（青/蓝/粉/橙/绿/紫）+ 白，
// 背景图极光/星空/城市夜/山峦/本地图片/不用背景图，透明度只用 15/30/45/60/80 五档。

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Shared native colors and shapes.
 *
 * 三套玻璃外观（暗夜玻璃 / 亮景玻璃 / 渐变极简）共用一套绘制逻辑：
 * 背景由 TvBackdrop 画壁纸，面板和卡片用半透明色叠在上面；
 * 透明度只作用在最底层的背景图上，面板保持固定通透度，保证盒子上不掉帧。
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
        palette("night", "暗夜玻璃", "city", "#0B0D12", "#141922", "#1D2430", "#5EEAD4", "#F3F4F6", "#A9B2BF", "#39404D"),
        palette("bright", "亮景玻璃", "hills", "#101A1B", "#1A2A2B", "#243839", "#7C8CFF", "#F2FBFA", "#AEC6C4", "#3E5A5B"),
        palette("gradient", "渐变极简", "aurora", "#111426", "#1A1E36", "#252B4A", "#A78BFA", "#F5F6FA", "#A7AEC7", "#3A3F63"),
    )

    /** 背景图：与 StarScout TV 同一套素材与命名。 */
    private val wallpaperKeys = listOf("aurora", "stars", "city", "hills", "local", "none")
    private val wallpaperLabels = listOf("极光", "星空", "城市夜", "山峦", "本地图片", "不用背景图")

    /** 旧版壁纸键（跟随外观主题/内置夜景/内置湖畔/内置渐变）落到新素材上。 */
    private val legacyWallpaperKeys = mapOf(
        "auto" to "aurora", "night" to "city", "lake" to "hills", "gradient" to "aurora",
    )

    var current: Palette = themes.first()
        private set

    /** 背景图透明度：档位照搬 StarScout（15/30/45/60/80），只作用在背景图层。 */
    val opacitySteps = listOf(15, 30, 45, 60, 80)
    var opacity: Int = 45
        private set

    /** 主题色覆盖；0 表示跟随当前外观主题的强调色。 */
    private var accentOverride: Int = 0

    /** 「玻璃」无色档：不点亮任何颜色，焦点只表现为一层通透玻璃高光。 */
    private var accentGlass: Boolean = false
    private var wallpaperChoice: String = "aurora"

    private fun prefs(context: Context) = context.getSharedPreferences("appearance", Context.MODE_PRIVATE)

    fun load(context: Context) {
        val p = prefs(context)
        val id = p.getString("theme", "night")
        current = themes.firstOrNull { it.id == id } ?: themes.first()
        val savedOpacity = p.getInt("opacity", 45)
        opacity = opacitySteps.minByOrNull { abs(it - savedOpacity) } ?: 45
        accentOverride = p.getInt("accent", 0)
        accentGlass = p.getBoolean("accent_glass", false)
        val saved = p.getString("wallpaper", "aurora") ?: "aurora"
        wallpaperChoice = when {
            saved in wallpaperKeys -> saved
            else -> legacyWallpaperKeys[saved] ?: "aurora"
        }
        if (wallpaperChoice == "local" && !LocalWallpaper.exists(context)) wallpaperChoice = "aurora"
    }

    fun select(context: Context, palette: Palette) {
        current = palette
        prefs(context).edit().putString("theme", palette.id).apply()
    }

    fun setOpacity(context: Context, value: Int) {
        opacity = opacitySteps.minByOrNull { abs(it - value) } ?: 45
        prefs(context).edit().putInt("opacity", opacity).apply()
    }

    fun setAccent(context: Context, color: Int?, glass: Boolean = false) {
        accentGlass = glass
        accentOverride = color ?: 0
        prefs(context).edit().putInt("accent", accentOverride).putBoolean("accent_glass", accentGlass).apply()
    }

    fun setWallpaper(context: Context, key: String) {
        wallpaperChoice = if (key in wallpaperKeys) key else "aurora"
        prefs(context).edit().putString("wallpaper", wallpaperChoice).apply()
    }

    val wallpaperOptions: List<Pair<String, String>> get() = wallpaperKeys.zip(wallpaperLabels)
    fun wallpaperOptionIndex(): Int = wallpaperKeys.indexOf(wallpaperChoice).coerceAtLeast(0)
    fun wallpaperLabel(): String = wallpaperLabels[wallpaperOptionIndex()]
    fun wallpaperKey(): String = wallpaperChoice

    /** 背景图可见度：直接就是档位值（0.15–0.8），与 StarScout 的背景层一致。 */
    fun wallpaperVisibility(): Float = opacity / 100f

    /** 面板不透明度：固定通透度，不再随透明度档位变化，避免面板跟着一起发灰。 */
    fun panelAlpha(): Float = .70f

    private fun veil(color: Int, alpha: Float): Int {
        val a = (Color.alpha(color) * alpha).toInt().coerceIn(0, 255)
        return Color.argb(a, Color.red(color), Color.green(color), Color.blue(color))
    }

    /** 玻璃面板：半透明底 + 1px 冷光描边 + 顶部高光，压在最底层背景图上。 */
    fun glass(context: Context, radius: Int = 10): Drawable {
        val d = context.resources.displayMetrics.density
        val body = GradientDrawable().apply {
            setColor(surface)
            cornerRadius = radius * d
            setStroke(maxOf(1, (1.2f * d).roundToInt()), veil(Color.WHITE, .16f))
        }
        val gloss = GradientDrawable(
            GradientDrawable.Orientation.TOP_BOTTOM,
            intArrayOf(veil(Color.WHITE, .12f), veil(Color.WHITE, .02f), veil(Color.BLACK, .12f)),
        ).apply { cornerRadius = radius * d }
        return LayerDrawable(arrayOf(body, gloss))
    }

    /** 焦点发光：外层主题色柔光 + 内层主题色描边，做出「亮起来」的通电感。 */
    fun glow(context: Context, fill: Int, border: Int, radius: Int = 7): Drawable {
        val d = context.resources.displayMetrics.density
        val halo = GradientDrawable().apply {
            setColor(Color.TRANSPARENT)
            cornerRadius = radius * d
            setStroke((9 * d).roundToInt(), veil(border, .30f))
        }
        val body = GradientDrawable().apply {
            setColor(fill)
            cornerRadius = radius * d
            setStroke(maxOf(1, (1.6f * d).roundToInt()), border)
        }
        return LayerDrawable(arrayOf(halo, body))
    }

    val background get() = current.background
    val surface get() = veil(current.surface, panelAlpha())
    val raised get() = veil(current.raised, panelAlpha())
    val accent get() = when {
        accentGlass -> Color.parseColor("#E8F0FA")
        accentOverride != 0 -> accentOverride
        else -> current.accent
    }
    val text get() = current.text
    val muted get() = current.muted
    val outline get() = current.outline
    const val POSTER_ASPECT = .7f

    /** 焦点底：主题色半透明实底；「玻璃」档换成无色通透高光。 */
    val accentFill get() = if (accentGlass) veil(Color.WHITE, .12f) else veil(accent, .26f)

    /** 「主题色」设置项的可选值：色值照搬 StarScout TV（暗色系那套发光色），另加「玻璃」无色档。 */
    data class AccentChoice(val label: String, val color: Int?, val glass: Boolean = false)
    val accentChoices = listOf(
        AccentChoice("跟随主题", null),
        AccentChoice("玻璃（无色，只有通透高光）", null, glass = true),
        AccentChoice("白", Color.parseColor("#FFFFFF")),
        AccentChoice("青", Color.parseColor("#5EEAD4")),
        AccentChoice("蓝", Color.parseColor("#7C8CFF")),
        AccentChoice("粉", Color.parseColor("#F472B6")),
        AccentChoice("橙", Color.parseColor("#FB923C")),
        AccentChoice("绿", Color.parseColor("#34D399")),
        AccentChoice("紫", Color.parseColor("#A78BFA")),
    )
    fun accentChoiceIndex(): Int {
        if (accentGlass) return 1
        if (accentOverride == 0) return 0
        return accentChoices.indexOfFirst { !it.glass && it.color == accentOverride }.coerceAtLeast(0)
    }
    fun accentLabel(): String = accentChoices[accentChoiceIndex()].label
    fun accentChoice(): AccentChoice = accentChoices[accentChoiceIndex()]
    fun setAccentChoice(context: Context, choice: AccentChoice) = setAccent(context, choice.color, choice.glass)

    fun shape(context: Context, color: Int, border: Int = Color.TRANSPARENT, radius: Int = 10) =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = radius * context.resources.displayMetrics.density
            setStroke((2 * context.resources.displayMetrics.density).toInt(), border)
        }

    fun card(context: Context, focused: Boolean, selected: Boolean = false): Drawable =
        if (focused) glow(context, accentFill, accent, 7) else GradientDrawable().apply {
            setColor(if (selected) raised else surface)
            cornerRadius = 7 * context.resources.displayMetrics.density
            setStroke(maxOf(1, (1.2f * context.resources.displayMetrics.density).roundToInt()), veil(Color.WHITE, .12f))
        }
}
