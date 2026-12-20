package com.spyou.watch_app

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import kotlin.math.abs

/**
 * Draggable Akatsuki side pill dock + collapse/expand arrow overlay hosted inside
 * [PhonePlayerActivity] when the Akatsuki player is selected.
 *
 * Uses direct translation/coordinates (`x`, `y`) for smooth, crash-free 2D dragging
 * anywhere on the player surface.
 */
@SuppressLint("ClickableViewAccessibility")
class AkatsukiDockOverlay(
    private val context: Context,
    private val container: FrameLayout,
    private val dockIds: List<String>,
    initialRight: Boolean,
    initialYFraction: Float,
    private val isMovie: Boolean,
    private val castSupported: Boolean,
    private val onInteract: () -> Unit,
    private val onAction: (String) -> Unit,
) {
    private val prefs = context.getSharedPreferences("akatsuki_dock_prefs", Context.MODE_PRIVATE)

    private var dockXFraction: Float = if (prefs.contains("dock_x")) {
        prefs.getFloat("dock_x", if (initialRight) 1f else 0f).coerceIn(0f, 1f)
    } else {
        if (prefs.getBoolean("side_right", initialRight)) 1f else 0f
    }
    private var dockYFraction: Float = if (prefs.contains("dock_y_norm")) {
        prefs.getFloat("dock_y_norm", 0.5f).coerceIn(0f, 1f)
    } else {
        ((prefs.getFloat("dock_y", initialYFraction).coerceIn(-0.9f, 0.9f) + 1f) / 2f).coerceIn(0f, 1f)
    }

    var dockRight: Boolean = dockXFraction >= 0.5f
        private set

    private var collapsed: Boolean = true
    private var drawerOpen: Boolean = false
    private var orderedRight: Boolean? = null

    private val density = context.resources.displayMetrics.density
    private fun dp(v: Int): Int = (v * density + 0.5f).toInt()

    private val rootRow = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        isClickable = false
        isFocusable = false
        elevation = dp(6).toFloat()
    }

    private val dockColumn = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
    }

    private val arrowIcon = ImageView(context).apply {
        setImageResource(R.drawable.phone_player_chevron)
        setColorFilter(Color.WHITE)
        scaleType = ImageView.ScaleType.CENTER_INSIDE
    }

    private val arrowBtn = FrameLayout(context).apply {
        isClickable = true
        isFocusable = true
        background = makeRippleSurface(dp(13).toFloat(), 0xCC111116.toInt(), 0x2EFFFFFF)
        addView(arrowIcon, FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER))
        setOnClickListener {
            onInteract()
            collapsed = !collapsed
            syncVisibility()
        }
    }

    private var pillScroll: ScrollView? = null

    init {
        buildDockColumn()
        attachDrag(arrowBtn)
        container.addView(
            rootRow,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP or Gravity.START,
            ),
        )
        container.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            rootRow.post { applyPosition() }
        }
        rootRow.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            rootRow.post { applyPosition() }
        }
        syncSideOrder()
        syncVisibility()
    }

    fun setDrawerOpen(open: Boolean) {
        drawerOpen = open
        rootRow.visibility = if (open || dockColumn.childCount == 0) View.GONE else View.VISIBLE
    }

    private fun makeRippleSurface(
        cornerRadius: Float,
        fillColor: Int,
        strokeColor: Int,
    ): RippleDrawable {
        val content = GradientDrawable().apply {
            setColor(fillColor)
            this.cornerRadius = cornerRadius
            setStroke(dp(1), strokeColor)
        }
        val mask = GradientDrawable().apply {
            setColor(Color.WHITE)
            this.cornerRadius = cornerRadius
        }
        return RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), content, mask)
    }

    private fun makeOvalRipple(fillColor: Int, strokeColor: Int): RippleDrawable {
        val content = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(fillColor)
            setStroke(dp(1), strokeColor)
        }
        val mask = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.WHITE)
        }
        return RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), content, mask)
    }

    private fun buildDockColumn() {
        dockColumn.removeAllViews()

        val showLock = dockIds.contains("lock")
        if (showLock) {
            val lockBtn = FrameLayout(context).apply {
                isClickable = true
                isFocusable = true
                background = makeOvalRipple(0xD9111116.toInt(), 0x2EFFFFFF)
                val icon = ImageView(context).apply {
                    setImageResource(R.drawable.phone_player_lock)
                    setColorFilter(Color.WHITE)
                }
                addView(
                    icon,
                    FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER),
                )
                setOnClickListener {
                    onInteract()
                    onAction("lock")
                }
            }
            attachDrag(lockBtn)
            dockColumn.addView(
                lockBtn,
                LinearLayout.LayoutParams(dp(38), dp(38)).apply {
                    bottomMargin = dp(6)
                },
            )
        }

        val pill = FrameLayout(context).apply {
            setPadding(0, dp(6), 0, dp(6))
            background = GradientDrawable().apply {
                setColor(0xD9111116.toInt())
                cornerRadius = dp(24).toFloat()
                setStroke(dp(1), 0x2EFFFFFF)
            }
        }
        attachDrag(pill)

        val scroll = ScrollView(context).apply {
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
        }
        pillScroll = scroll

        val pillList = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        for (id in dockIds) {
            if (id == "lock") continue
            if (id == "episodes" && isMovie) continue
            if (id == "cast" && !castSupported) continue
            val itemView = createDockItem(id) ?: continue
            attachDrag(itemView)
            pillList.addView(
                itemView,
                LinearLayout.LayoutParams(dp(42), dp(34)),
            )
        }

        if (pillList.childCount > 0) {
            scroll.addView(
                pillList,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ),
            )
            pill.addView(
                scroll,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ),
            )
            dockColumn.addView(
                pill,
                LinearLayout.LayoutParams(dp(46), ViewGroup.LayoutParams.WRAP_CONTENT),
            )
        }

        rootRow.visibility = if (dockColumn.childCount == 0 || drawerOpen) View.GONE else View.VISIBLE
    }

    private fun createDockItem(id: String): View? {
        val resId = when (id) {
            "subtitles" -> R.drawable.phone_player_captions
            "pip" -> R.drawable.phone_player_pip
            "audio" -> R.drawable.phone_player_tracks
            "sources" -> R.drawable.phone_player_sources
            "quality" -> R.drawable.phone_player_quality
            "speed" -> R.drawable.phone_player_speed
            "cast" -> R.drawable.phone_player_cast
            "fit" -> R.drawable.phone_player_display
            "episodes" -> R.drawable.phone_player_episodes
            "rotate" -> R.drawable.phone_player_rotate
            "info" -> R.drawable.phone_player_info
            "more" -> R.drawable.phone_player_tune
            else -> return null
        }
        return iconDockBtn(resId, id)
    }

    private fun iconDockBtn(resId: Int, actionId: String): View = FrameLayout(context).apply {
        isClickable = true
        isFocusable = true
        background = makeOvalRipple(Color.TRANSPARENT, Color.TRANSPARENT)
        val iv = ImageView(context).apply {
            setImageResource(resId)
            setColorFilter(Color.WHITE)
        }
        addView(iv, FrameLayout.LayoutParams(dp(19), dp(19), Gravity.CENTER))
        setOnClickListener {
            onInteract()
            onAction(actionId)
        }
    }

    private fun syncSideOrder() {
        if (orderedRight == dockRight && rootRow.childCount == 2) return
        orderedRight = dockRight
        rootRow.removeAllViews()
        val arrowLp = LinearLayout.LayoutParams(dp(24), dp(44))
        val dockLp = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply {
            if (dockRight) leftMargin = dp(6) else rightMargin = dp(6)
        }
        if (dockRight) {
            rootRow.addView(arrowBtn, arrowLp)
            rootRow.addView(dockColumn, dockLp)
        } else {
            rootRow.addView(dockColumn, dockLp)
            rootRow.addView(arrowBtn, arrowLp)
        }
        rootRow.bringToFront()
    }

    private fun syncVisibility() {
        val pointRight = if (dockRight) !collapsed else collapsed
        arrowIcon.rotation = if (pointRight) 0f else 180f
        dockColumn.visibility = if (collapsed) View.GONE else View.VISIBLE
        rootRow.bringToFront()
        rootRow.post { applyPosition() }
    }

    private fun applyPosition() {
        if (!rootRow.isAttachedToWindow) return
        val cw = container.width
        val ch = container.height
        if (cw <= 0 || ch <= 0) return

        // Cap pill scroll height on compact screens so it never clips off-screen.
        pillScroll?.let { scroll ->
            val maxPillH = (ch * 0.58f).toInt().coerceAtLeast(dp(120))
            val lp = scroll.layoutParams
            if (lp != null && scroll.measuredHeight > maxPillH && lp.height != maxPillH) {
                lp.height = maxPillH
                scroll.layoutParams = lp
            }
        }

        val rw = rootRow.width.takeIf { it > 0 } ?: dp(76)
        val rh = rootRow.height.takeIf { it > 0 } ?: dp(44)
        val padX = dp(10).toFloat()
        val padY = dp(12).toFloat()
        val maxX = (cw - rw - padX).coerceAtLeast(padX)
        val maxY = (ch - rh - padY).coerceAtLeast(padY)
        val targetX = padX + (maxX - padX) * dockXFraction.coerceIn(0f, 1f)
        val targetY = padY + (maxY - padY) * dockYFraction.coerceIn(0f, 1f)
        rootRow.x = targetX.coerceIn(padX, maxX)
        rootRow.y = targetY.coerceIn(padY, maxY)
    }

    private fun attachDrag(target: View) {
        val slop = ViewConfiguration.get(context).scaledTouchSlop
        var downRawX = 0f
        var downRawY = 0f
        var startRowX = 0f
        var startRowY = 0f
        var dragging = false

        target.setOnTouchListener { v, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downRawX = ev.rawX
                    downRawY = ev.rawY
                    startRowX = rootRow.x
                    startRowY = rootRow.y
                    dragging = false
                    false
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = ev.rawX - downRawX
                    val dy = ev.rawY - downRawY
                    if (!dragging && (abs(dx) > slop || abs(dy) > slop)) {
                        dragging = true
                        v.isPressed = false
                        v.cancelLongPress()
                        v.parent?.requestDisallowInterceptTouchEvent(true)
                        onInteract()
                    }
                    if (dragging) {
                        val cw = container.width.toFloat().coerceAtLeast(1f)
                        val ch = container.height.toFloat().coerceAtLeast(1f)
                        val rw = rootRow.width.toFloat().coerceAtLeast(1f)
                        val rh = rootRow.height.toFloat().coerceAtLeast(1f)
                        val padX = dp(10).toFloat()
                        val padY = dp(12).toFloat()
                        val maxX = (cw - rw - padX).coerceAtLeast(padX)
                        val maxY = (ch - rh - padY).coerceAtLeast(padY)
                        rootRow.x = (startRowX + dx).coerceIn(padX, maxX)
                        rootRow.y = (startRowY + dy).coerceIn(padY, maxY)
                    }
                    dragging
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (dragging) {
                        val cw = container.width.toFloat().coerceAtLeast(1f)
                        val ch = container.height.toFloat().coerceAtLeast(1f)
                        val rw = rootRow.width.toFloat().coerceAtLeast(1f)
                        val rh = rootRow.height.toFloat().coerceAtLeast(1f)
                        val padX = dp(10).toFloat()
                        val padY = dp(12).toFloat()
                        val usableX = (cw - rw - padX * 2f).coerceAtLeast(1f)
                        val usableY = (ch - rh - padY * 2f).coerceAtLeast(1f)
                        dockXFraction = ((rootRow.x - padX) / usableX).coerceIn(0f, 1f)
                        dockYFraction = ((rootRow.y - padY) / usableY).coerceIn(0f, 1f)
                        val nextRight = dockXFraction >= 0.5f
                        val sideChanged = nextRight != dockRight
                        dockRight = nextRight
                        prefs.edit()
                            .putFloat("dock_x", dockXFraction)
                            .putFloat("dock_y_norm", dockYFraction)
                            .putBoolean("side_right", dockRight)
                            .apply()
                        if (sideChanged) {
                            rootRow.post {
                                syncSideOrder()
                                syncVisibility()
                            }
                        }
                        true
                    } else {
                        false
                    }
                }
                else -> false
            }
        }
    }
}
