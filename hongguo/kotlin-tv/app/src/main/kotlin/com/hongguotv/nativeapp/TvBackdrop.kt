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

/** 壁纸素材按需解码并缓存；不做实时高斯模糊，素材本身已经是虚化过的。 */
internal object TvWallpapers {
    private val cache = HashMap<String, Bitmap?>()

    fun bitmap(context: Context, key: String): Bitmap? {
        if (cache.containsKey(key)) return cache[key]
        val id = when (key) {
            "night" -> R.drawable.wall_night
            "lake" -> R.drawable.wall_lake
            "gradient" -> R.drawable.wall_gradient
            else -> 0
        }
        val bitmap = if (id == 0) null else runCatching {
            BitmapFactory.decodeResource(
                context.resources, id,
                BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.RGB_565 },
            )
        }.getOrNull()
        cache[key] = bitmap
        return bitmap
    }
}

/** 壁纸 + 压暗渐变，铺在窗口最底层，所有半透明面板都叠在它上面。 */
internal class TvBackdrop(context: Context) : Drawable() {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val scrim = Paint(Paint.ANTI_ALIAS_FLAG)
    private val image: Bitmap? = TvWallpapers.bitmap(context, TvStyle.wallpaperKey())
    private val wallpaperAlpha = (TvStyle.wallpaperVisibility() * 255).toInt().coerceIn(0, 255)

    override fun draw(canvas: Canvas) {
        val area = bounds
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
        } else {
            canvas.drawColor(TvStyle.background)
        }
        scrim.shader = LinearGradient(
            0f, area.top.toFloat(), 0f, area.bottom.toFloat(),
            intArrayOf(0x33000000, 0x77000000, 0xB3000000.toInt()), floatArrayOf(0f, .55f, 1f), Shader.TileMode.CLAMP,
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
