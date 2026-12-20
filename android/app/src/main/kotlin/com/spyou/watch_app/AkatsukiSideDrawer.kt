package com.spyou.watch_app

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.min

/**
 * Native Akatsuki side drawer matching [_StudioSideDrawer] from the Flutter
 * Akatsuki overlay: vertical icon rail + translucent panel with Sources,
 * Quality, Audio, Subtitles, Speed, and More (Aspect Ratio, Zoom, Video Enhance
 * modes: Natural / Vivid / Bright, Captions, PiP, Rotate, Cast, Info, Decoder).
 */
class AkatsukiSideDrawer(
    private val context: Context,
    private val container: FrameLayout,
    private val callbacks: Callbacks,
) {
    enum class Tab(val title: String) {
        SOURCES("Sources"),
        QUALITY("Quality"),
        AUDIO("Audio"),
        SUBTITLES("Subtitles"),
        SPEED("Speed"),
        MORE("More"),
    }

    data class SourceChoice(
        val index: Int,
        val label: String,
        val host: String,
        val quality: String?,
        val selected: Boolean,
        val onSelect: () -> Unit,
    )

    data class OptionChoice(
        val title: String,
        val subtitle: String = "",
        val trailing: String? = null,
        val selected: Boolean = false,
        val onSelect: () -> Unit,
    )

    interface Callbacks {
        fun onInteract()
        fun onVisibilityChanged(open: Boolean)
        fun isDockRight(): Boolean
        fun loadSources(onLoaded: (List<SourceChoice>) -> Unit)
        fun getQualities(): List<OptionChoice>
        fun getAudioOptions(): List<OptionChoice>
        fun getSubtitleOptions(): List<OptionChoice>
        fun getSubtitleActions(): List<OptionChoice>
        fun getCurrentSpeed(): Float
        fun getEndsAtLabel(): String
        fun onSelectSpeed(rate: Float)
        fun getFitIndex(): Int
        fun onSelectFitIndex(idx: Int)
        fun getZoomPct(): Int
        fun onZoomDelta(delta: Int)
        fun getEnhancePreset(): String
        fun onSelectEnhance(preset: String)
        fun areCaptionsOn(): Boolean
        fun onToggleCaptions()
        fun onPip()
        fun onRotate()
        fun canCast(): Boolean
        fun onCast()
        fun onInfo()
        fun onDecoder()
        fun onSleepTimer()
        fun onSwitchPlayer()
    }

    private val density = context.resources.displayMetrics.density
    private fun dp(v: Int): Int = (v * density + 0.5f).toInt()

    private val accentColor = 0xFFE50914.toInt()
    private var currentTab: Tab? = null

    private val backdrop = FrameLayout(context).apply {
        setBackgroundColor(0x55000000)
        visibility = View.GONE
        isClickable = true
        isFocusable = true
        setOnClickListener { close() }
    }

    private val drawerRow = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        setBackgroundColor(0xF0121218.toInt())
        isClickable = true
        isFocusable = true
    }

    private val rail = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setBackgroundColor(0xCC0D0D12.toInt())
    }

    private val bodyCol = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(14), dp(12), dp(14), dp(14))
    }

    private val headerTitle = TextView(context).apply {
        setTextColor(Color.WHITE)
        textSize = 15f
        typeface = Typeface.DEFAULT_BOLD
    }

    private val contentScroll = ScrollView(context).apply {
        isVerticalScrollBarEnabled = false
        overScrollMode = View.OVER_SCROLL_NEVER
    }

    private val contentList = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
    }

    init {
        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(
                headerTitle,
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f),
            )
            val closeBtn = TextView(context).apply {
                text = "✕"
                setTextColor(0xB3FFFFFF.toInt())
                textSize = 16f
                gravity = Gravity.CENTER
                setOnClickListener { close() }
            }
            addView(closeBtn, LinearLayout.LayoutParams(dp(34), dp(34)))
        }
        val divider = View(context).apply {
            setBackgroundColor(0x1AFFFFFF)
        }
        contentScroll.addView(
            contentList,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        bodyCol.addView(
            header,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        bodyCol.addView(
            divider,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(1)).apply {
                topMargin = dp(6)
                bottomMargin = dp(10)
            },
        )
        bodyCol.addView(
            contentScroll,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f),
        )

        backdrop.addView(
            drawerRow,
            FrameLayout.LayoutParams(dp(360), ViewGroup.LayoutParams.MATCH_PARENT),
        )
        container.addView(
            backdrop,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
    }

    val isOpen: Boolean
        get() = currentTab != null

    fun open(tab: Tab) {
        callbacks.onInteract()
        currentTab = tab
        val w = container.width.takeIf { it > 0 } ?: context.resources.displayMetrics.widthPixels
        val drawerW = min((w * 0.62f).toInt(), dp(460))
        val dockRight = callbacks.isDockRight()
        drawerRow.layoutParams = FrameLayout.LayoutParams(
            drawerW,
            ViewGroup.LayoutParams.MATCH_PARENT,
            if (dockRight) Gravity.END else Gravity.START,
        )
        drawerRow.removeAllViews()
        if (dockRight) {
            drawerRow.addView(rail, LinearLayout.LayoutParams(dp(56), ViewGroup.LayoutParams.MATCH_PARENT))
            drawerRow.addView(bodyCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f))
        } else {
            drawerRow.addView(bodyCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f))
            drawerRow.addView(rail, LinearLayout.LayoutParams(dp(56), ViewGroup.LayoutParams.MATCH_PARENT))
        }
        backdrop.visibility = View.VISIBLE
        backdrop.bringToFront()
        callbacks.onVisibilityChanged(true)
        render()
    }

    fun close() {
        if (currentTab == null) return
        currentTab = null
        backdrop.visibility = View.GONE
        callbacks.onVisibilityChanged(false)
        callbacks.onInteract()
    }

    private fun render() {
        val tab = currentTab ?: return
        headerTitle.text = tab.title
        rebuildRail(tab)
        contentList.removeAllViews()
        contentScroll.scrollTo(0, 0)
        when (tab) {
            Tab.SOURCES -> renderSources()
            Tab.QUALITY -> renderOptionList(callbacks.getQualities(), "Single quality")
            Tab.AUDIO -> renderOptionList(callbacks.getAudioOptions(), "No audio tracks")
            Tab.SUBTITLES -> renderSubtitles()
            Tab.SPEED -> renderSpeed()
            Tab.MORE -> renderMore()
        }
    }

    private fun rebuildRail(active: Tab) {
        rail.removeAllViews()
        val tabs = listOf(
            Tab.SOURCES to R.drawable.phone_player_sources,
            Tab.QUALITY to R.drawable.phone_player_quality,
            Tab.AUDIO to R.drawable.phone_player_tracks,
            Tab.SUBTITLES to null,
            Tab.SPEED to R.drawable.phone_player_speed,
            Tab.MORE to R.drawable.phone_player_more,
        )
        for ((t, iconRes) in tabs) {
            val selected = t == active
            val btn = FrameLayout(context).apply {
                isClickable = true
                isFocusable = true
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (selected) accentColor else Color.TRANSPARENT)
                }
                if (iconRes != null) {
                    val iv = ImageView(context).apply {
                        setImageResource(iconRes)
                        setColorFilter(if (selected) Color.WHITE else 0xB3FFFFFF.toInt())
                    }
                    addView(iv, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
                } else {
                    val tv = TextView(context).apply {
                        text = "CC"
                        gravity = Gravity.CENTER
                        textSize = 12f
                        typeface = Typeface.DEFAULT_BOLD
                        setTextColor(if (selected) Color.WHITE else 0xB3FFFFFF.toInt())
                    }
                    addView(tv, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                }
                setOnClickListener {
                    callbacks.onInteract()
                    currentTab = t
                    render()
                }
            }
            rail.addView(
                btn,
                LinearLayout.LayoutParams(dp(40), dp(40)).apply {
                    topMargin = dp(4)
                    bottomMargin = dp(4)
                },
            )
        }
    }

    private fun renderSources() {
        val loader = ProgressBar(context).apply { isIndeterminate = true }
        contentList.addView(
            loader,
            LinearLayout.LayoutParams(dp(32), dp(32)).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = dp(24)
            },
        )
        callbacks.loadSources { sources ->
            if (currentTab != Tab.SOURCES) return@loadSources
            contentList.removeAllViews()
            if (sources.isEmpty()) {
                addEmptyText("No alternate sources")
                return@loadSources
            }
            for (s in sources) {
                addOptionCard(
                    title = s.label,
                    subtitle = s.host,
                    trailing = s.quality,
                    selected = s.selected,
                    leadingNumber = s.index + 1,
                    onTap = {
                        s.onSelect()
                        close()
                    },
                )
            }
        }
    }

    private fun renderSubtitles() {
        for (act in callbacks.getSubtitleActions()) {
            addOptionCard(
                title = act.title,
                subtitle = act.subtitle,
                trailing = act.trailing ?: "→",
                selected = act.selected,
                onTap = {
                    close()
                    act.onSelect()
                },
            )
        }
        val opts = callbacks.getSubtitleOptions()
        for (o in opts) {
            addOptionCard(
                title = o.title,
                subtitle = o.subtitle,
                trailing = o.trailing,
                selected = o.selected,
                onTap = {
                    o.onSelect()
                    close()
                },
            )
        }
    }

    private fun renderOptionList(items: List<OptionChoice>, emptyMsg: String) {
        if (items.isEmpty()) {
            addEmptyText(emptyMsg)
            return
        }
        for (o in items) {
            addOptionCard(
                title = o.title,
                subtitle = o.subtitle,
                trailing = o.trailing,
                selected = o.selected,
                onTap = {
                    o.onSelect()
                    close()
                },
            )
        }
    }

    private fun renderSpeed() {
        val current = callbacks.getCurrentSpeed()
        val endsAt = callbacks.getEndsAtLabel()
        val topRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            val rateTv = TextView(context).apply {
                val label = if (current == current.toInt().toFloat()) "${current.toInt()}×" else "${current}×"
                text = label
                setTextColor(Color.WHITE)
                textSize = 26f
                typeface = Typeface.DEFAULT_BOLD
            }
            addView(rateTv, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            if (endsAt.isNotEmpty()) {
                val endsTv = TextView(context).apply {
                    text = endsAt
                    setTextColor(0xB3FFFFFF.toInt())
                    textSize = 12f
                }
                addView(endsTv)
            }
        }
        contentList.addView(
            topRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(12) },
        )

        val rates = floatArrayOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f, 2.5f, 3.0f)
        for (rowIdx in rates.indices step 3) {
            val row = LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
            }
            for (c in 0 until 3) {
                val idx = rowIdx + c
                if (idx >= rates.size) break
                val r = rates[idx]
                val sel = kotlin.math.abs(current - r) < 0.01f
                val chip = TextView(context).apply {
                    text = if (r == r.toInt().toFloat()) "${r.toInt()}×" else "${r}×"
                    gravity = Gravity.CENTER
                    setTextColor(Color.WHITE)
                    textSize = 13f
                    typeface = Typeface.DEFAULT_BOLD
                    setPadding(0, dp(10), 0, dp(10))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(12).toFloat()
                        setColor(if (sel) accentColor else 0xFF22222A.toInt())
                        setStroke(dp(1), if (sel) accentColor else 0x1AFFFFFF)
                    }
                    setOnClickListener {
                        callbacks.onSelectSpeed(r)
                        close()
                    }
                }
                row.addView(
                    chip,
                    LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                        if (c < 2) rightMargin = dp(8)
                    },
                )
            }
            contentList.addView(
                row,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ).apply { bottomMargin = dp(8) },
            )
        }
    }

    private fun renderMore() {
        addSectionLabel("PICTURE")
        addSubLabel("Aspect ratio")
        val fitIdx = callbacks.getFitIndex()
        val fitRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        val fitLabels = listOf("Fit", "Fill", "Crop")
        fitLabels.forEachIndexed { idx, label ->
            val sel = fitIdx == idx
            val btn = TextView(context).apply {
                text = label
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                setPadding(0, dp(10), 0, dp(10))
                background = GradientDrawable().apply {
                    cornerRadius = dp(12).toFloat()
                    setColor(if (sel) 0x40E50914 else 0xFF1E1E26.toInt())
                    setStroke(dp(1), if (sel) accentColor else 0x1FFFFFFF)
                }
                setOnClickListener {
                    callbacks.onSelectFitIndex(idx)
                    render()
                }
            }
            fitRow.addView(
                btn,
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (idx < 2) rightMargin = dp(8)
                },
            )
        }
        contentList.addView(
            fitRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(12) },
        )

        val zoomPct = callbacks.getZoomPct()
        val zoomRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            val infoCol = LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(TextView(context).apply {
                    text = "Zoom"
                    setTextColor(Color.WHITE)
                    textSize = 13.5f
                    typeface = Typeface.DEFAULT_BOLD
                })
                addView(TextView(context).apply {
                    text = "Crop black bars or shrink picture"
                    setTextColor(0x99FFFFFF.toInt())
                    textSize = 11f
                })
            }
            addView(infoCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))

            fun zoomStepBtn(label: String, delta: Int) = TextView(context).apply {
                text = label
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                textSize = 16f
                typeface = Typeface.DEFAULT_BOLD
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(0xFF22222A.toInt())
                    setStroke(dp(1), 0x1FFFFFFF)
                }
                setOnClickListener {
                    callbacks.onZoomDelta(delta)
                    render()
                }
            }
            addView(zoomStepBtn("−", -5), LinearLayout.LayoutParams(dp(32), dp(32)))
            addView(TextView(context).apply {
                text = "$zoomPct%"
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                setPadding(dp(8), 0, dp(8), 0)
            })
            addView(zoomStepBtn("+", 5), LinearLayout.LayoutParams(dp(32), dp(32)))
        }
        contentList.addView(
            zoomRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(14) },
        )

        addSectionLabel("VIDEO ENHANCE")
        val enhance = callbacks.getEnhancePreset()
        val presets = listOf(
            Triple("natural", "Natural", "Nothing applied — picture as sent"),
            Triple("vivid", "Vivid", "Bright, punchy, high-saturation animation"),
            Triple("bright", "Bright", "Lifts picture in a bright room"),
        )
        for ((key, title, sub) in presets) {
            addOptionCard(
                title = title,
                subtitle = sub,
                selected = enhance == key,
                onTap = {
                    callbacks.onSelectEnhance(key)
                    render()
                },
            )
        }

        addSectionLabel("PLAYBACK")
        val captionsOn = callbacks.areCaptionsOn()
        addOptionCard(
            title = "Captions",
            subtitle = if (captionsOn) "On" else "Off",
            trailing = if (captionsOn) "On" else "Off",
            selected = captionsOn,
            onTap = {
                callbacks.onToggleCaptions()
                close()
            },
        )
        addOptionCard(
            title = "Picture in picture",
            subtitle = "Pop video out over other apps",
            trailing = "→",
            selected = false,
            onTap = {
                close()
                callbacks.onPip()
            },
        )
        addOptionCard(
            title = "Rotate",
            subtitle = "Cycle screen orientation",
            trailing = "→",
            selected = false,
            onTap = {
                callbacks.onRotate()
                render()
            },
        )
        if (callbacks.canCast()) {
            addOptionCard(
                title = "Cast",
                subtitle = "Stream to Chromecast / TV",
                trailing = "→",
                selected = false,
                onTap = {
                    close()
                    callbacks.onCast()
                },
            )
        }
        addOptionCard(
            title = "Sleep timer",
            subtitle = "Pause or close after timer",
            trailing = "→",
            selected = false,
            onTap = {
                close()
                callbacks.onSleepTimer()
            },
        )
        addOptionCard(
            title = "Decoder",
            subtitle = "Switch hardware / software decoding",
            trailing = "→",
            selected = false,
            onTap = {
                close()
                callbacks.onDecoder()
            },
        )
        addOptionCard(
            title = "Playback info",
            subtitle = "Resolution, bitrate & stats",
            trailing = "→",
            selected = false,
            onTap = {
                close()
                callbacks.onInfo()
            },
        )
        addOptionCard(
            title = "Switch player",
            subtitle = "Change playback engine",
            trailing = "→",
            selected = false,
            onTap = {
                close()
                callbacks.onSwitchPlayer()
            },
        )
    }

    private fun addSectionLabel(label: String) {
        contentList.addView(
            TextView(context).apply {
                text = label
                setTextColor(0x8AFFFFFF.toInt())
                textSize = 11f
                typeface = Typeface.DEFAULT_BOLD
                letterSpacing = 0.08f
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                topMargin = dp(4)
                bottomMargin = dp(8)
            },
        )
    }

    private fun addSubLabel(label: String) {
        contentList.addView(
            TextView(context).apply {
                text = label
                setTextColor(Color.WHITE)
                textSize = 13.5f
                typeface = Typeface.DEFAULT_BOLD
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(8) },
        )
    }

    private fun addEmptyText(msg: String) {
        contentList.addView(
            TextView(context).apply {
                text = msg
                setTextColor(0x8AFFFFFF.toInt())
                textSize = 13f
                gravity = Gravity.CENTER
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(24) },
        )
    }

    private fun addOptionCard(
        title: String,
        subtitle: String = "",
        trailing: String? = null,
        selected: Boolean = false,
        leadingNumber: Int? = null,
        onTap: () -> Unit,
    ) {
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            isClickable = true
            isFocusable = true
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(if (selected) 0x29E50914 else 0xFF1D1D24.toInt())
                setStroke(dp(1), if (selected) accentColor else 0x1AFFFFFF)
            }
            setOnClickListener {
                callbacks.onInteract()
                onTap()
            }
        }

        val leadView = TextView(context).apply {
            if (leadingNumber != null) {
                text = "$leadingNumber"
                setTextColor(if (selected) accentColor else 0x8AFFFFFF.toInt())
                typeface = Typeface.DEFAULT_BOLD
                textSize = 13f
            } else {
                text = if (selected) "◉" else "○"
                setTextColor(if (selected) accentColor else 0x61FFFFFF)
                textSize = 15f
            }
            gravity = Gravity.CENTER
        }
        card.addView(leadView, LinearLayout.LayoutParams(dp(22), ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            rightMargin = dp(8)
        })

        val textCol = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(TextView(context).apply {
                text = title
                setTextColor(Color.WHITE)
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
            if (subtitle.isNotEmpty()) {
                addView(TextView(context).apply {
                    text = subtitle
                    setTextColor(0x99FFFFFF.toInt())
                    textSize = 11f
                    maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                })
            }
        }
        card.addView(textCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))

        if (!trailing.isNullOrEmpty()) {
            val badge = TextView(context).apply {
                text = trailing
                setTextColor(Color.WHITE)
                textSize = 11f
                typeface = Typeface.DEFAULT_BOLD
                setPadding(dp(8), dp(4), dp(8), dp(4))
                background = GradientDrawable().apply {
                    cornerRadius = dp(8).toFloat()
                    setColor(0x1AFFFFFF)
                }
            }
            card.addView(badge, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                leftMargin = dp(8)
            })
        }

        contentList.addView(
            card,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(8) },
        )
    }
}
