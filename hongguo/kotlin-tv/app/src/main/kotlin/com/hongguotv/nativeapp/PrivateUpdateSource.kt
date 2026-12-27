// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

// 私有发行线的更新源：只读个人私有仓库的 Release。
// 官方更新源（N3urda/hongguoTV）的包用作者自己的证书签名，装不进本机这份重签过的包，
// 所以本地发行线必须有自己的检查入口，否则只会白弹一次“安装失败”。

import com.hongguotv.core.AppUpdate
import com.hongguotv.core.AppUpdateSource
import com.hongguotv.core.UpdateFiles
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/**
 * 走 GitHub 官方 API 读取私有仓库的最新 Release：
 * - 标签形如 `switch-260000008`，末尾数字就是 versionCode；
 * - Release 说明里带一行 `sha256=<64位十六进制>`；
 * - 资产名任意，取第一个 `.apk`。
 * 资产下载走 `/releases/assets/{id}` 并带 `Accept: application/octet-stream`，
 * 这是私有仓库唯一稳定的下载姿势（浏览器型下载地址对私有仓库需要网页登录态）。
 */
internal class PrivateUpdateSource private constructor(
    private val owner: String,
    private val repo: String,
    private val token: String,
    private val sdk: Int,
) : AppUpdateSource {

    private val http = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .callTimeout(6, TimeUnit.MINUTES)
        .build()
    private val executor = Executors.newSingleThreadExecutor()
    private val active = ConcurrentHashMap.newKeySet<Call>()
    private val generation = AtomicLong()

    private fun api(prefix: String, path: String, accept: String = "application/vnd.github+json"): Request =
        Request.Builder()
            .url(prefix + "https://api.github.com/repos/$owner/$repo/$path")
            .header("Authorization", "Bearer $token")
            .header("Accept", accept)
            .header("X-GitHub-Api-Version", "2022-11-28")
            .header("User-Agent", "HongguoTV-Private-Updater")
            .build()

    /**
     * 镜像优先、直连兜底。
     *
     * 国内不挂代理直连 GitHub 经常几十 KB/s 甚至直接连不上，所以先把请求发给
     * gh-proxy.com 这类加速镜像（它会原样转发 Authorization 头，私有仓库照样能取），
     * 这条通道失败再退回 api.github.com 直连。顺序与 StarScout 一致：先镜像，后直连。
     */
    private val routes = listOf("https://gh-proxy.com/", "")

    /** 逐条通道尝试，前一条失败才换下一条；全失败时抛出最后一条的错误。 */
    private fun <T> viaRoutes(
        path: String,
        accept: String = "application/vnd.github+json",
        action: (okhttp3.Response) -> T,
    ): T {
        var last: IOException? = null
        for (prefix in routes) {
            if (Thread.currentThread().isInterrupted) throw IOException("下载已取消")
            try {
                return call(api(prefix, path, accept), action)
            } catch (error: IOException) {
                // 用户取消不是通道问题，不能再换通道重试。
                if (error.message == "下载已取消") throw error
                last = error
            }
        }
        throw last ?: IOException("更新检查失败")
    }

    private fun <T> call(request: Request, action: (okhttp3.Response) -> T): T {
        val ticket = generation.get()
        if (Thread.currentThread().isInterrupted) throw IOException("下载已取消")
        val call = http.newCall(request)
        active.add(call)
        try {
            return call.execute().use { response ->
                if (generation.get() != ticket) throw IOException("下载已取消")
                if (!response.isSuccessful) {
                    throw IOException(
                        when (response.code) {
                            401, 403 -> "更新检查失败：私有仓库凭据无效"
                            404 -> "更新检查失败：找不到发行包"
                            else -> "更新检查失败（${response.code}）"
                        },
                    )
                }
                action(response)
            }
        } finally {
            active.remove(call)
        }
    }

    override fun latest(): AppUpdate = viaRoutes("releases/latest") { response ->
        val body = response.body?.string() ?: throw IOException("更新信息为空")
        val release = JSONObject(body)
        val tag = release.optString("tag_name")
        val versionCode = Regex("(\\d{6,})").find(tag)?.groupValues?.getOrNull(1)?.toLongOrNull()
            ?: throw IOException("发行标签里没有版本号")
        val notes = release.optString("body").take(1500)
        val sha256 = Regex("(?i)sha256\\s*[:=]\\s*([0-9a-f]{64})")
            .find(notes)?.groupValues?.getOrNull(1)?.lowercase()
            ?: throw IOException("发行说明里缺少校验值")
        val assets = release.optJSONArray("assets") ?: throw IOException("发行包里没有安装包")
        val apk = (0 until assets.length())
            .map { assets.getJSONObject(it) }
            .firstOrNull { it.optString("name").endsWith(".apk", ignoreCase = true) }
            ?: throw IOException("发行包里没有安装包")
        val versionName = release.optString("name").ifBlank { tag }
        AppUpdate(
            versionCode = versionCode,
            versionName = versionName,
            minSdk = 24,
            tag = tag,
            fileName = apk.optString("name"),
            size = apk.optLong("size"),
            sha256 = sha256,
            notes = notes,
        )
    }

    override fun download(update: AppUpdate, file: File, progress: (Int) -> Unit) {
        if (UpdateFiles.verify(file, update)) return
        val assetId = viaRoutes("releases/latest") { response ->
            val assets = JSONObject(response.body?.string().orEmpty()).optJSONArray("assets")
            (0 until (assets?.length() ?: 0))
                .map { assets!!.getJSONObject(it) }
                .firstOrNull { it.optString("name") == update.fileName }
                ?.optLong("id")
                ?: throw IOException("发行包里没有安装包")
        }
        viaRoutes("releases/assets/$assetId", "application/octet-stream") { response ->
            val body = response.body ?: throw IOException("安装包为空")
            if (body.contentLength() >= 0 && body.contentLength() != update.size)
                throw IOException("安装包长度异常")
            progress(0)
            body.byteStream().use { UpdateFiles.receive(it, file, update, progress) }
        }
    }

    override fun cancel() {
        generation.incrementAndGet()
        val calls = active.toList()
        if (calls.isNotEmpty()) executor.execute { calls.forEach { it.cancel() } }
    }

    override fun close() {
        cancel()
        executor.shutdown()
        http.connectionPool.evictAll()
    }

    companion object {
        /** 没有配置私有发行线时返回 null，更新入口会退回官方源的默认行为。 */
        fun create(sdk: Int = android.os.Build.VERSION.SDK_INT): AppUpdateSource? {
            val owner = BuildConfig.UPDATE_REPO_OWNER.trim()
            val repo = BuildConfig.UPDATE_REPO_NAME.trim()
            val token = BuildConfig.UPDATE_REPO_TOKEN.trim()
            if (owner.isEmpty() || repo.isEmpty() || token.isEmpty()) return null
            return PrivateUpdateSource(owner, repo, token, sdk)
        }
    }
}
