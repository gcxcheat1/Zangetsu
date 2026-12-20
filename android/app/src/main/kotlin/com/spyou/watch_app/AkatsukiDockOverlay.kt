package com.spyou.watch_app

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/**
 * Draggable Akatsuki side pill dock + collapse/expand arrow overlay hosted inside
 * [PhonePlayerActivity] when the Akatsuki player is selected.
 *
 * Uses Android Player's ExoPlayer engine and native menus while preserving
 * Akatsuki's draggable side dock, lock button, and collapse arrow.
 */
@SuppressLint("ClickableViewAccessibility")
class AkatsukiDockOverlay(
    private val context: Context,
    private val container: FrameLayout,
    private val dockIds: List<String>,
    initialRight: Boolean,
    initialYFraction: Float,
    private val isMovie: Boolean,
    private val onInteract: () -> Unit,
    private val onAction: (String) -> Unit,
) {
    private val prefs = context.getSharedPreferences("akatsuki_dock_prefs", Context.MODE_PRIVATE)
    private var dockRight: Boolean = prefs.getBoolean("side_right", initialRight)
    private var dockYFraction: Float = prefs.getFloat("dock_y", initialYFraction).coerceIn(-0.9f, 0.9f)
    private var collapsed: Boolean = true

    private val density = context.resources.displayMetrics.density
    private fun dp(v: Int): Int = (v * density + 0.5f).toInt()

    private val rootRow = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
    }
    private val dockColumn = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
    }
    private val arrowBtn = TextView(context).apply {
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        textSize = 15f
        typeface = Typeface.DEFAULT_BOLD
        background = GradientDrawable().apply {
            setColor(0xCC121216.toInt())
            cornerRadius = dp(14).toFloat()
            setStroke(dp(1), 0x22FFFFFF)
        }
        setOnClickListener {
            onInteract()
            collapsed = !collapsed
            syncLayout()
        }
    }

    init {
        buildDockColumn()
        attachDrag(arrowBtn)
        container.addView(
            rootRow,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        container.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            applyPosition()
        }
        syncLayout()
    }

    private fun buildDockColumn() {
        dockColumn.removeAllViews()

        val lockBtn = FrameLayout(context).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xCC121216.toInt())
                setStroke(dp(1), 0x22FFFFFF)
            }
            val icon = ImageView(context).apply {
                setImageResource(android.R.drawable.ic_lock_lock)
                setColorFilter(Color.WHITE)
            }
            addView(
                icon,
                FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER),
            )
            setOnClickListener {
                onInteract()
                onAction("lock")
            }
        }
        attachDrag(lockBtn)
        dockColumn.addView(
            lockBtn,
            LinearLayout.LayoutParams(dp(40), dp(40)).apply {
                bottomMargin = dp(6)
            },
        )

        val pill = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, dp(8), 0, dp(8))
            background = GradientDrawable().apply {
                setColor(0xD9121216.toInt())
                cornerRadius = dp(26).toFloat()
                setStroke(dp(1), 0x22FFFFFF)
            }
        }
        attachDrag(pill)

        val effectiveIds = if (dockIds.isEmpty()) {
            listOf("subtitles", "audio", "more", "episodes", "pip")
        } else {
            dockIds
        }

        for (id in effectiveIds) {
            if (id == "episodes" && isMovie) continue
            val itemView = createDockItem(id) ?: continue
            attachDrag(itemView)
            pill.addView(
                itemView,
                LinearLayout.LayoutParams(dp(46), dp(38)),
            )
        }

        dockColumn.addView(
            pill,
            LinearLayout.LayoutParams(dp(50), ViewGroup.LayoutParams.WRAP_CONTENT),
        )
    }

    private fun createDockItem(id: String): View? {
        return when (id) {
            "subtitles" -> textDockBtn("CC", "subtitles")
            "pip" -> textDockBtn("PiP", "pip")
            "audio" -> iconDockBtn(R.drawable.phone_player_tracks, "audio")
            "sources" -> iconDockBtn(R.drawable.phone_player_sources, "sources")
            "quality" -> iconDockBtn(R.drawable.phone_player_quality, "quality")
            "speed" -> iconDockBtn(R.drawable.phone_player_speed, "speed")
            "episodes" -> iconDockBtn(R.drawable.phone_player_episodes, "episodes")
            "rotate" -> iconDockBtn(R.drawable.phone_player_rotate, "rotate")
            "more" -> iconDockBtn(R.drawable.phone_player_more, "more")
            else -> null
        }
    }

    private fun textDockBtn(label: String, actionId: String): View = TextView(context).apply {
        text = label
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        textSize = 12.5f
        typeface = Typeface.DEFAULT_BOLD
        setOnClickListener {
            onInteract()
            onAction(actionId)
        }
    }

    private fun iconDockBtn(resId: Int, actionId: String): View = FrameLayout(context).apply {
        val iv = ImageView(context).apply {
            setImageResource(resId)
            setColorFilter(Color.WHITE)
        }
        addView(iv, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
        setOnClickListener {
            onInteract()
            onAction(actionId)
        }
    }

    private fun syncLayout() {
        rootRow.removeAllViews()
        val arrowLp = LinearLayout.LayoutParams(dp(26), dp(42))
        val pointInward = if (dockRight) !collapsed else collapsed
        arrowBtn.text = if (pointInward) "›" else "‹"
        if (dockRight) {
            rootRow.addView(arrowBtn, arrowLp)
            if (!collapsed) {
                dockColumn.visibility = View.VISIBLE
                rootRow.addView(
                    dockColumn,
                    LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                    ).apply { leftMargin = dp(6) },
                )
            }
        } else {
            if (!collapsed) {
                dockColumn.visibility = View.VISIBLE
                rootRow.addView(
                    dockColumn,
                    LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                    ).apply { rightMargin = dp(6) },
                )
            }
            rootRow.addView(arrowBtn, arrowLp)
        }
        applyPosition()
    }

    private fun applyPosition() {
        val lp = rootRow.layoutParams as? FrameLayout.LayoutParams ?: return
        val w = container.width
        val h = container.height
        lp.gravity = Gravity.TOP or (if (dockRight) Gravity.END else Gravity.START)
        lp.rightMargin = if (dockRight) dp(12) else 0
        lp.leftMargin = if (!dockRight) dp(12) else 0
        if (h > 0) {
            val topPad = dp(20)
            val botPad = dp(24)
            val usableH = (h - topPad - botPad - rootRow.height).coerceAtLeast(1)
            val norm = ((dockYFraction + 1f) / 2f).coerceIn(0f, 1f)
            lp.topMargin = topPad + (usableH * norm).toInt()
        } else {
            lp.gravity = Gravity.CENTER_VERTICAL or (if (dockRight) Gravity.END else Gravity.START)
        }
        if (w > 0) {
            rootRow.translationX = 0f
            rootRow.translationY = 0f
        }
        rootRow.layoutParams = lp
    }

    private fun attachDrag(target: View) {
        val slop = ViewConfiguration.get(context).scaledTouchSlop
        var downX = 0f
        var downY = 0f
        var dragging = false
        target.setOnTouchListener { v, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX
                    downY = ev.rawY
                    dragging = false
                    false
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = ev.rawX - downX
                    val dy = ev.rawY - downY
                    if (!dragging && (abs(dx) > slop || abs(dy) > slop)) {
                        dragging = true
                        onInteract()
                    }
                    if (dragging) {
                        rootRow.translationX = dx
                        rootRow.translationY = dy
                    }
                    dragging
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (dragging) {
                        val dx = ev.rawX - downX
                        val dy = ev.rawY - downY
                        val w = container.width.toFloat().coerceAtLeast(1f)
                        val h = container.height.toFloat().coerceAtLeast(1f)
                        val threshold = w * 0.25f
                        dockRight = if (dockRight) dx > -threshold else dx > threshold
                        val trackH = (h - dp(60)).coerceAtLeast(120f) / 2f
                        dockYFraction = (dockYFraction + dy / trackH).coerceIn(-0.9f, 0.9f)
                        prefs.edit()
                            .putBoolean("side_right", dockRight)
                            .putFloat("dock_y", dockYFraction)
                            .apply()
                        rootRow.translationX = 0f
                        rootRow.translationY = 0f
                        syncLayout()
                        true
                    } else {
                        v.performClick()
                        false
                    }
                }
                else -> false
            }
        }
    }
}
