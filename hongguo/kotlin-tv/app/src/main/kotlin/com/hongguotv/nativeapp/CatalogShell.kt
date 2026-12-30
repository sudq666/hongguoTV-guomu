// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import android.content.Context
import android.graphics.Color
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ImageView
import android.widget.ScrollView
import android.widget.Space
import android.widget.TextView

internal interface HandlesHorizontalKeys

/** Fixed navigation rail. Content geometry never changes when the rail gains focus. */
internal class CatalogShell(
    context: Context,
    private val phone: (View) -> Unit = {},
    private val developer: (View) -> Unit = {},
    guomuEnabled: Boolean = false,
    private val navigate: (Int) -> Unit,
) : LinearLayout(context) {
    val body = LinearLayout(context).apply { orientation = VERTICAL }
    private val rail = LinearLayout(context).apply { orientation = VERTICAL }
    private val destinations = buildList {
        addAll(listOf(0 to "首页", 8 to "随心看", 1 to "找剧", 7 to "搜索", 2 to "排行榜", 3 to "我的", 9 to "扫码"))
        if (guomuEnabled) add(20 to "开发者模式")
        add(6 to "设置")
    }
    private val buttons = mutableListOf<TextView>()
    private var remembered: View? = null
    private var selectedDestination = 0
    val navigation: List<TextView>
        get() = (0..8).map { index -> buttons[destinations.indexOfFirst { it.first == if (index in 3..5) 3 else index }] }

    val hasNavigationFocus: Boolean get() = rail.hasFocus()

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    init {
        val compact = resources.configuration.screenHeightDp < 480
        orientation = HORIZONTAL
        // 侧栏和主体都透出底层壁纸，玻璃观感靠半透明面板叠加。
        setBackgroundColor(Color.TRANSPARENT)
        rail.setPadding(dp(10), dp(if (compact) 10 else 16), dp(10), dp(if (compact) 12 else 16))
        rail.setBackgroundColor(Color.TRANSPARENT)
        // 侧栏顶部品牌图：宽度铺满侧栏，按原图比例保持不变形、不裁切。
        rail.addView(ImageView(context).apply {
            setImageResource(R.drawable.brand_tv)
            scaleType = ImageView.ScaleType.FIT_CENTER
            adjustViewBounds = true
            contentDescription = "红果TV"
        }, LayoutParams(-1, LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dp(if (compact) 10 else 14)
            topMargin = dp(if (compact) 0 else 2)
        })
        destinations.forEach { (index, label) ->
            if (index == 9) rail.addView(Space(context), LayoutParams(1, 0, 1f))
            // 开发者模式是 5 字长名，侧栏较窄，字号和内边距收紧一点以保证整名显示完整。
            val devEntry = index == 20
            val button = TextView(context).apply {
                id = View.generateViewId()
                text = label
                if (index == 9) contentDescription = "手机扫码控制"
                if (index == 20) contentDescription = "开发者模式"
                textSize = when {
                    devEntry -> 11f
                    compact -> 13f
                    else -> 14f
                }
                maxLines = 1
                isFocusable = true
                isClickable = true
                gravity = android.view.Gravity.CENTER_VERTICAL
                setPadding(dp(if (devEntry) 8 else 10), dp(if (compact) 6 else 10), dp(if (devEntry) 4 else 8), dp(if (compact) 6 else 10))
                compoundDrawablePadding = dp(if (devEntry) 4 else 9)
                setCompoundDrawablesWithIntrinsicBounds(TvGlyph(index, dp(if (devEntry) 14 else 18), TvStyle.muted), null, null, null)
                isSelected = index == selectedDestination
                fun paint() {
                    paintNavigation(this)
                }
                setOnFocusChangeListener { _, _ -> paint() }
                setOnClickListener {
                    when (index) {
                        9 -> phone(this)
                        20 -> developer(this)
                        else -> if (index != selectedDestination) navigate(index) else restoreContent()
                    }
                }
                paint()
            }
            buttons += button
            rail.addView(button, LayoutParams(-1, dp(if (compact) 28 else 38)).apply { bottomMargin = dp(if (compact) 2 else 6) })
        }
        val railScroll = ScrollView(context).apply {
            isFillViewport = true
            isFocusable = false
            isVerticalScrollBarEnabled = false
            addView(rail, FrameLayout.LayoutParams(-1, -2))
        }
        addView(railScroll, LayoutParams(dp(112), -1))
        body.setPadding(dp(24), dp(18), dp(24), dp(16))
        addView(body, LayoutParams(0, -1, 1f))
    }

    private fun paintNavigation(button: TextView) {
        val focused = button.hasFocus()
        // 焦点/选中：焦点实底翻深墨字（与右侧设置行一致，不沿用前景白字），选中半透明实底 + 主题色文字。
        val ink = if (focused) TvStyle.onAccent else if (button.isSelected) TvStyle.accent else TvStyle.muted
        button.background = TvStyle.shape(
            context,
            if (focused) TvStyle.accent else if (button.isSelected) TvStyle.accentFill else Color.TRANSPARENT,
            if (button.isSelected && !focused) TvStyle.accent else Color.TRANSPARENT,
            radius = 12,
        )
        button.setTextColor(ink)
        button.typeface = if (button.isSelected || focused) android.graphics.Typeface.DEFAULT_BOLD else android.graphics.Typeface.DEFAULT
        (button.compoundDrawables[0] as? TvGlyph)?.let { it.ink = ink; it.invalidateSelf() }
    }

    fun select(index: Int) {
        selectedDestination = if (index in 3..5) 3 else index
        buttons.forEachIndexed { i, button ->
            button.isSelected = destinations[i].first == selectedDestination
            paintNavigation(button)
        }
    }

    fun clearBody() {
        remembered = null
        body.removeAllViews()
    }

    private fun inContent(view: View?): Boolean {
        var current = view
        while (current != null) {
            if (current === body) return true
            current = current.parent as? View
        }
        return false
    }

    override fun requestChildFocus(child: View, focused: View) {
        if (inContent(focused)) remembered = focused
        super.requestChildFocus(child, focused)
    }

    fun restoreContent(): Boolean {
        val target = remembered?.takeIf { inContent(it) && it.isShown && it.isFocusable }
            ?: body.getFocusables(FOCUS_FORWARD).firstOrNull()
        return target?.requestFocus() == true
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val focused = findFocus()
        val index = buttons.indexOf(focused)
        if (index >= 0 && event.keyCode in listOf(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN,
                KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT)) {
            if (event.action == KeyEvent.ACTION_DOWN) when (event.keyCode) {
                KeyEvent.KEYCODE_DPAD_UP -> buttons[(index - 1).coerceAtLeast(0)].requestFocus()
                KeyEvent.KEYCODE_DPAD_DOWN -> buttons[(index + 1).coerceAtMost(buttons.lastIndex)].requestFocus()
                KeyEvent.KEYCODE_DPAD_RIGHT -> restoreContent()
            }
            return true
        }
        // Resolve vertical movement inside the content first, independent of the rail's
        // geometry and stale nextFocus IDs. At the top, provide a direct route home.
        val vertical = event.keyCode == KeyEvent.KEYCODE_DPAD_UP || event.keyCode == KeyEvent.KEYCODE_DPAD_DOWN
        if (event.action == KeyEvent.ACTION_DOWN && vertical && inContent(focused) &&
            focused !is android.widget.AbsListView) {
            val direction = if (event.keyCode == KeyEvent.KEYCODE_DPAD_UP) FOCUS_UP else FOCUS_DOWN
            val next = focused?.focusSearch(direction)
            if (next == null || next === focused || !inContent(next)) {
                val contentTarget = android.view.FocusFinder.getInstance()
                    .findNextFocus(body, focused, direction)
                    ?.takeIf { it !== focused && inContent(it) }
                if (contentTarget != null) contentTarget.requestFocus()
                else if (direction == FOCUS_UP) navigation[selectedDestination].requestFocus()
                return true
            }
        }
        if (event.action == KeyEvent.ACTION_DOWN && event.keyCode == KeyEvent.KEYCODE_DPAD_LEFT &&
            inContent(focused) && focused !is android.widget.AbsListView && focused !is HandlesHorizontalKeys) {
            val next = focused?.focusSearch(FOCUS_LEFT)
            if (next == null || !inContent(next) || next === focused) {
                navigation[selectedDestination].requestFocus()
                return true
            }
        }
        val handled = super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN && vertical && inContent(focused) && !inContent(findFocus())) {
            focused?.requestFocus()
            return true
        }
        return handled
    }
}
