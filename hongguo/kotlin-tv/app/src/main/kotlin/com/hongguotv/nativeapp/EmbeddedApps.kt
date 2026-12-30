package com.hongguotv.nativeapp

/**
 * 开发者模式下并列的两个内嵌应用。
 *
 * 红果是宿主，两个内嵌包都随红果一起下发：安装包放在 assets 下，
 * 第一次用到时才解到缓存目录交给系统安装器，装好后由宿主用显式组件唤起。
 */
internal data class EmbeddedApp(
    val key: String,
    val label: String,
    val packageName: String,
    /** assets 下的安装包文件名。 */
    val asset: String,
    /** 显式组件入口；为空时回退到系统 launcher 意图。 */
    val activity: String?,
) {
    companion object {
        /** 果幕（Flutter TV 版）。 */
        val GUOMU = EmbeddedApp(
            key = "guomu",
            label = "果幕",
            packageName = "com.guomu.huangguo",
            asset = "guomu.apk",
            activity = "com.guomu.huangguo.MainActivity",
        )

        /** i短剧（video-diy，电视入口 TvActivity）。 */
        val IDUANJU = EmbeddedApp(
            key = "iduanju",
            label = "i短剧",
            packageName = "app.iduanju",
            asset = "iduanju.apk",
            activity = "app.iduanju.ui.tv.TvActivity",
        )

        val ALL = listOf(GUOMU, IDUANJU)
    }
}
