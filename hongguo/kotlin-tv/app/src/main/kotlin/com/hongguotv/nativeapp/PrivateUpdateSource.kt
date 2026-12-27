// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

// 私有发行线的更新源：只读个人私有仓库的 Release。
// 官方更新源（N3urda/hongguoTV）的包用作者自己的证书签名，装不进本机这份重签过的包，
// 所以本地发行线必须有自己的检查入口，否则只会白弹一次“安装失败”。
//
// 这一版把“发布信息”改成机器可读字段（写在 Release 正文里）：
//   versionCode=260000014
//   versionName=0.16.37-guomu.switch.10
//   minSdk=24
//   size=36083953
//   sha256=<64 位十六进制>
//   apk=https://<自建 CDN 直链>
// 下载优先走 apk 直链（国内 CDN，实测 MB/s 级），失败再退回 GitHub 资产通道。
// 发布名、标签只作展示与兜底，不再参与安装校验，避免“发布名写得随意导致装不上”。

import com.hongguotv.core.AppUpdate
import com.hongguotv.core.AppUpdateSource
import com.hongguotv.core.UpdateFiles
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * 走 GitHub 官方 API 读取私有仓库的最新 Release：
 * - 正文里的 `versionCode/versionName/minSdk/size/sha256/apk` 是权威信息；
 * - 标签形如 `switch-260000014`，末尾数字只作 versionCode 兜底；
 * - 下载优先级：正文 `apk` 自建直链 > gh-proxy 镜像的资产接口 > api.github.com 直连。
 */
internal class PrivateUpdateSource private constructor(
    private val owner: String,
    private val repo: String,
    private val token: String,
    private val sdk: Int,
) : AppUpdateSource {

    private val http = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .callTimeout(10, TimeUnit.MINUTES)
        .retryOnConnectionFailure(true)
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
     * 镜像优先、直连兜底（只用于体积很小的 JSON 请求）。
     *
     * 国内不挂代理直连 GitHub 经常几十 KB/s 甚至直接连不上，所以先把请求发给
     * gh-proxy.com 这类加速镜像（它会原样转发 Authorization 头，私有仓库照样能取），
     * 这条通道失败再退回 api.github.com 直连。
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

    /** 从发布正文里取 `key=value` 或 `key: value` 形式的字段。 */
    private fun field(body: String, key: String): String? =
        Regex("(?im)^\\s*$key\\s*[:=]\\s*(\\S+)\\s*$").find(body)?.groupValues?.getOrNull(1)

    override fun latest(): AppUpdate = viaRoutes("releases/latest") { response ->
        val body = response.body?.string() ?: throw IOException("更新信息为空")
        val release = JSONObject(body)
        val tag = release.optString("tag_name")
        val notes = release.optString("body").take(1500)
        val versionCode =
            field(notes, "versionCode")?.toLongOrNull()
                ?: Regex("(\\d{6,})").find(tag)?.groupValues?.getOrNull(1)?.toLongOrNull()
                ?: throw IOException("发行标签里没有版本号")
        val versionName =
            field(notes, "versionName")?.takeIf { it.isNotBlank() }
                ?: release.optString("name").ifBlank { tag }
        val sha256 =
            field(notes, "sha256")?.lowercase()?.takeIf { it.matches(Regex("[0-9a-f]{64}")) }
                ?: Regex("(?i)sha256\\s*[:=]\\s*([0-9a-f]{64})")
                    .find(notes)?.groupValues?.getOrNull(1)?.lowercase()
                ?: throw IOException("发行说明里缺少校验值")
        val assets = release.optJSONArray("assets") ?: throw IOException("发行包里没有安装包")
        val apk = (0 until assets.length())
            .map { assets.getJSONObject(it) }
            .firstOrNull { it.optString("name").endsWith(".apk", ignoreCase = true) }
            ?: throw IOException("发行包里没有安装包")
        val size = field(notes, "size")?.toLongOrNull() ?: apk.optLong("size")
        val minSdk = field(notes, "minSdk")?.toIntOrNull() ?: 24
        // 自建 CDN 直链：必须是 https，且只信任我们自己的分发域名，防止被塞入任意地址。
        val mirror = field(notes, "apk")
            ?.takeIf { it.startsWith("https://") && DOWNLOAD_HOSTS.any { host -> it.contains("//$host/") } }
        AppUpdate(
            versionCode = versionCode,
            versionName = versionName,
            minSdk = minSdk,
            tag = tag,
            fileName = apk.optString("name"),
            size = size,
            sha256 = sha256,
            notes = notes,
            mirrorUrl = mirror,
        )
    }

    private data class Channel(val url: String, val auth: Boolean)

    /** 通道清单：镜像资产接口优先（国内快，转发 Authorization），GitHub 直连兜底；自建 CDN 直链有则最优先。 */
    private fun channels(update: AppUpdate, assetId: Long?): List<Channel> {
        val list = ArrayList<Channel>()
        update.mirrorUrl?.let { list += Channel(it, false) }
        if (assetId != null && assetId > 0) {
            list += Channel(
                "https://gh-proxy.com/https://api.github.com/repos/$owner/$repo/releases/assets/$assetId",
                true,
            )
            list += Channel(
                "https://ghfast.top/https://api.github.com/repos/$owner/$repo/releases/assets/$assetId",
                true,
            )
            list += Channel(
                "https://api.github.com/repos/$owner/$repo/releases/assets/$assetId",
                true,
            )
        }
        return list
    }

    private fun assetId(update: AppUpdate): Long? = runCatching {
        viaRoutes("releases/latest") { response ->
            val assets = JSONObject(response.body?.string().orEmpty()).optJSONArray("assets")
            (0 until (assets?.length() ?: 0))
                .map { assets!!.getJSONObject(it) }
                .firstOrNull { it.optString("name") == update.fileName }
                ?.optLong("id")
                ?: 0L
        }
    }.getOrNull()

    override fun download(update: AppUpdate, file: File, progress: (Int) -> Unit) {
        if (UpdateFiles.verify(file, update)) return
        val part = File(file.parentFile, file.name + ".part")
        file.parentFile?.mkdirs()
        // 残留的部分下载只在片段明显偏大、或本就不完整时清理；正常断点保留以便续传。
        if (part.exists() && (part.length() >= update.size || part.length() <= 0L)) part.delete()
        val id = assetId(update)
        var last: IOException? = null
        for (channel in channels(update, id)) {
            if (Thread.currentThread().isInterrupted) throw IOException("下载已取消")
            try {
                stream(channel, update, part, progress)
                if (!UpdateFiles.verify(part, update)) {
                    part.delete()
                    throw IOException("安装包校验未通过，请重新下载")
                }
                if (!part.renameTo(file)) throw IOException("无法保存安装包")
                return
            } catch (error: IOException) {
                if (error.message == "下载已取消") throw error
                // 校验不过 / 长度异常：清掉残片，下一通道从头重下，避免坏片段续传污染整包。
                if (part.exists() && !UpdateFiles.verify(part, update)) part.delete()
                last = error
            }
        }
        throw last ?: IOException("更新下载失败，请稍后重试")
    }

    /** 单个通道的下载：支持断点续传，并在长期低速时主动切到下一通道。 */
    private fun stream(channel: Channel, update: AppUpdate, part: File, progress: (Int) -> Unit) {
        val offset = if (part.exists()) part.length() else 0L
        val builder = Request.Builder()
            .url(channel.url)
            .header("User-Agent", "HongguoTV-Private-Updater")
            .header("Cache-Control", "no-cache")
        if (channel.auth) builder.header("Authorization", "Bearer $token")
        if (offset > 0) builder.header("Range", "bytes=$offset-")
        val call = http.newCall(builder.build())
        active.add(call)
        val written = AtomicLong(offset)
        val stop = AtomicBoolean(false)
        // 低速看门狗：连续约 6 秒低于 60KB/s 就放弃这条通道，换下一条。
        val watchdog = Thread {
            var lastBytes = offset
            var lastAt = System.currentTimeMillis()
            var slow = 0
            while (!stop.get()) {
                try {
                    Thread.sleep(2000)
                } catch (_: InterruptedException) {
                    return@Thread
                }
                val now = System.currentTimeMillis()
                val bytes = written.get()
                val span = (now - lastAt).coerceAtLeast(1)
                val kbps = (bytes - lastBytes) * 1000 / span / 1024
                slow = if (kbps < 60) slow + 1 else 0
                lastBytes = bytes
                lastAt = now
                if (slow >= 3) {
                    call.cancel()
                    return@Thread
                }
            }
        }.apply {
            isDaemon = true
            name = "hongguotv-update-speed"
            start()
        }
        try {
            call.execute().use { response ->
                if (response.code == 416) throw IOException("续传位置异常")
                if (!response.isSuccessful) throw IOException("下载通道不可用（${response.code}）")
                val body = response.body ?: throw IOException("安装包为空")
                RandomAccessFile(part, "rw").use { raf ->
                    // 通道忽略 Range 时从头写，避免把整包追加到已有片段后面。
                    val start =
                        if (offset > 0 && response.code != 206) {
                            raf.setLength(0)
                            0L
                        } else {
                            offset
                        }
                    raf.seek(start)
                    var total = start
                    var lastPercent = -1
                    progress((total * 100 / update.size).toInt())
                    body.byteStream().use { input ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            if (Thread.currentThread().isInterrupted) throw IOException("下载已取消")
                            val n = input.read(buffer)
                            if (n < 0) break
                            total += n
                            if (total > update.size) throw IOException("安装包长度异常")
                            raf.write(buffer, 0, n)
                            written.set(total)
                            val percent = (total * 100 / update.size).toInt()
                            if (percent != lastPercent) {
                                lastPercent = percent
                                progress(percent)
                            }
                        }
                    }
                    raf.fd.sync()
                    if (total != update.size) throw IOException("下载未完成")
                }
            }
        } finally {
            stop.set(true)
            watchdog.interrupt()
            active.remove(call)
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
        /** 允许自建直链的分发域名。 */
        private val DOWNLOAD_HOSTS = listOf("aka.doubaocdn.com")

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
