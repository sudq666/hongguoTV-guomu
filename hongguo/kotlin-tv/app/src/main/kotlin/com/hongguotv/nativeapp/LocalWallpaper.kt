// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

// 电视本机图片做背景图：列出媒体库和常见图片目录里的图片，选中后拷进应用私有目录，
// 之后即使原图被删或 U 盘拔掉也不影响壁纸，也不用长期持有读取权限。

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.provider.MediaStore
import android.widget.ImageView
import androidx.core.content.ContextCompat
import java.io.File
import java.io.FileOutputStream

internal object LocalWallpaper {
    private const val FILE_NAME = "wallpaper.jpg"
    private const val MAX_WIDTH = 1920
    private const val THUMB_WIDTH = 320
    private const val MAX_ITEMS = 80

    fun file(context: Context): File = File(context.filesDir, FILE_NAME)

    fun exists(context: Context): Boolean = file(context).let { it.isFile && it.length() > 0 }

    fun readPermission(): String =
        if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES
        else Manifest.permission.READ_EXTERNAL_STORAGE

    fun hasReadAccess(context: Context): Boolean {
        if (ContextCompat.checkSelfPermission(context, readPermission()) == PackageManager.PERMISSION_GRANTED) return true
        // Android 13+ 上部分电视仍只给旧的存储权限，两种都认。
        return Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    }

    /** 本机可选图片：路径 -> 显示名（媒体库优先，再兜底扫常见目录和 U 盘）。 */
    fun candidates(context: Context): List<Pair<String, String>> {
        val found = LinkedHashMap<String, String>()
        runCatching {
            context.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Images.Media.DATA, MediaStore.Images.Media.DISPLAY_NAME),
                null, null,
                "${MediaStore.Images.Media.DATE_ADDED} DESC",
            )?.use { cursor ->
                val dataIndex = cursor.getColumnIndex(MediaStore.Images.Media.DATA)
                val nameIndex = cursor.getColumnIndex(MediaStore.Images.Media.DISPLAY_NAME)
                while (cursor.moveToNext() && found.size < MAX_ITEMS) {
                    if (dataIndex < 0) break
                    val path = cursor.getString(dataIndex) ?: continue
                    if (!File(path).isFile) continue
                    val name = if (nameIndex >= 0) cursor.getString(nameIndex) else File(path).name
                    found[path] = name ?: File(path).name
                }
            }
        }
        if (found.size < MAX_ITEMS) {
            for (path in scanDirectories()) {
                if (found.size >= MAX_ITEMS) break
                found.putIfAbsent(path, File(path).name)
            }
        }
        return found.map { it.key to it.value }
    }

    private fun scanDirectories(): List<String> {
        val roots = mutableListOf(
            "/sdcard/Pictures", "/sdcard/DCIM", "/sdcard/Download", "/sdcard/Movies",
            "/sdcard/图片", "/sdcard/截图", "/sdcard/Screenshots", "/sdcard/Wallpapers",
        )
        runCatching {
            File("/storage").listFiles()?.filter { it.isDirectory && it.name != "emulated" && it.name != "self" }
                ?.forEach { roots += "${it.absolutePath}/Pictures" }
        }
        val images = ArrayList<String>()
        for (root in roots) {
            collect(File(root), images, 0)
            if (images.size >= MAX_ITEMS) break
        }
        return images
    }

    private fun collect(directory: File, out: MutableList<String>, depth: Int) {
        if (depth > 3 || out.size >= MAX_ITEMS) return
        val children = runCatching { directory.listFiles() }.getOrNull() ?: return
        children.sortedByDescending { it.isFile }.forEach { child ->
            if (out.size >= MAX_ITEMS) return
            if (child.isDirectory) collect(child, out, depth + 1)
            else if (isImage(child)) out += child.absolutePath
        }
    }

    private fun isImage(file: File): Boolean {
        if (!file.isFile || file.length() < 4096) return false
        return file.name.substringAfterLast('.', "").lowercase() in setOf("jpg", "jpeg", "png", "webp", "bmp")
    }

    /** 把选中的图片缩放后拷进私有目录，供壁纸层读取。 */
    fun save(context: Context, path: String): Boolean = runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= MAX_WIDTH) sample *= 2
        val bitmap = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return false
        val scaled = if (bitmap.width > MAX_WIDTH) {
            val height = (bitmap.height.toFloat() * MAX_WIDTH / bitmap.width).toInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(bitmap, MAX_WIDTH, height, true).also { if (it !== bitmap) bitmap.recycle() }
        } else {
            bitmap
        }
        val target = file(context)
        target.parentFile?.mkdirs()
        FileOutputStream(target).use { scaled.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        scaled.recycle()
        true
    }.getOrDefault(false)

    fun loadThumb(view: ImageView, path: String) {
        runCatching {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (bounds.outWidth > 0 && bounds.outWidth / (sample * 2) >= THUMB_WIDTH) sample *= 2
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        }.getOrNull()?.let { view.setImageBitmap(it) } ?: view.setImageDrawable(null)
    }
}
