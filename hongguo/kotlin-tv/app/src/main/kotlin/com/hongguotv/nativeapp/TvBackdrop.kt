// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Shader
import android.graphics.drawable.Drawable

/** 壁纸素材按需解码并缓存；解码时先降采样，铺满屏幕后自然带一层柔和虚化，接近 StarScout 的 backdrop-filter。 */
internal object TvWallpapers {
    private val cache = HashMap<String, Bitmap?>()

    /** 内置背景图：素材取自 StarScout TV 的 bg 目录。 */
    fun drawableId(key: String): Int = when (key) {
        "aurora" -> R.drawable.wall_aurora
        "stars" -> R.drawable.wall_stars
        "city" -> R.drawable.wall_city
        "hills" -> R.drawable.wall_hills
        else -> 0
    }

    fun bitmap(context: Context, key: String): Bitmap? {
        // 本地图片换过之后尺寸会变，缓存键带上文件信息，避免一直显示旧图。
        val cacheKey = if (key == "local") {
            LocalWallpaper.file(context).let { "local:${it.length()}:${it.lastModified()}" }
        } else {
            key
        }
        if (cache.containsKey(cacheKey)) return cache[cacheKey]
        // 降采样到 1/4 再拉大铺屏 = 便宜的虚化，避免壁纸细节跟文字抢对比度。
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.RGB_565
            inSampleSize = 4
        }
        val bitmap = when {
            key == "none" -> null
            key == "local" -> runCatching {
                BitmapFactory.decodeFile(LocalWallpaper.file(context).absolutePath, options)
            }.getOrNull()
            else -> drawableId(key).takeIf { it != 0 }?.let { id ->
                runCatching { BitmapFactory.decodeResource(context.resources, id, options) }.getOrNull()
            }
        }
        cache[cacheKey] = bitmap
        return bitmap
    }
}

/** 壁纸 + 压暗/提亮渐变，铺在窗口最底层，所有半透明面板都叠在它上面。 */
internal class TvBackdrop(context: Context) : Drawable() {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val scrim = Paint(Paint.ANTI_ALIAS_FLAG)
    private val image: Bitmap? = TvWallpapers.bitmap(context, TvStyle.wallpaperKey())
    private val wallpaperAlpha = (TvStyle.wallpaperVisibility() * 255).toInt().coerceIn(0, 255)
    private val base = TvStyle.background

    override fun draw(canvas: Canvas) {
        val area = bounds
        canvas.drawColor(base)
        val bitmap = image
        if (bitmap != null) {
            val scale = maxOf(area.width().toFloat() / bitmap.width, area.height().toFloat() / bitmap.height)
            val dx = area.left + (area.width() - bitmap.width * scale) / 2f
            val dy = area.top + (area.height() - bitmap.height * scale) / 2f
            paint.alpha = wallpaperAlpha
            canvas.save()
            canvas.translate(dx, dy)
            canvas.scale(scale, scale)
            canvas.drawBitmap(bitmap, 0f, 0f, paint)
            canvas.restore()
        }
        // 深色：自上而下压黑，保证白膜面板上的白字吃亏不多；浅色：提白，让深墨字始终好读。
        val s = TvStyle.scrimColor
        val top = android.graphics.Color.argb(
            (android.graphics.Color.alpha(s) * .55f).toInt(),
            android.graphics.Color.red(s), android.graphics.Color.green(s), android.graphics.Color.blue(s),
        )
        scrim.shader = LinearGradient(
            0f, area.top.toFloat(), 0f, area.bottom.toFloat(),
            intArrayOf(top, s), floatArrayOf(0f, 1f), Shader.TileMode.CLAMP,
        )
        canvas.drawRect(area, scrim)
        scrim.shader = null
    }

    override fun setAlpha(alpha: Int) {
        // 透明度由「壁纸透明度」设置控制，这里不接受外部覆盖。
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
    }

    @Suppress("DEPRECATION")
    override fun getOpacity(): Int = PixelFormat.OPAQUE
}
