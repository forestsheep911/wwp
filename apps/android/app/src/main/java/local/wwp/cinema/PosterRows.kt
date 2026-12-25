package local.wwp.cinema

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.*
import java.util.concurrent.Executor

// ListView recycles complete rows. The loader holds only currently attached cells.
internal class PosterRows(
    private val context: Context, private val client: CatalogClient, private val films: List<CatalogFilm>,
    private val marks: Map<String, WatchMark>, private val columns: Int, private val width: Int,
    private val worker: Executor, private val active: () -> Boolean, private val select: (CatalogFilm) -> Unit
) : BaseAdapter() {
    private val main = Handler(Looper.getMainLooper())
    private val waiting = linkedMapOf<Cell, String>()
    private val failed = mutableSetOf<String>()
    private var fetching = false
    private fun dp(n: Int) = (context.resources.displayMetrics.density * n).toInt()
    override fun getCount() = (films.size + columns - 1) / columns
    override fun getItem(position: Int) = films[position * columns]
    override fun getItemId(position: Int) = position.toLong()
    override fun areAllItemsEnabled() = false
    override fun isEnabled(position: Int) = false

    private fun pump() {
        if (!active() || fetching) return
        val path = waiting.values.firstOrNull() ?: return
        fetching = true
        worker.execute {
            val bitmap = client.poster(path)
            main.post {
                fetching = false
                if (!active()) return@post
                if (bitmap == null) failed.add(path)
                for (cell in waiting.filterValues { it == path }.keys) {
                    waiting.remove(cell)
                    cell.display(bitmap)
                }
                pump()
            }
        }
    }

    private inner class Cell : LinearLayout(context) {
        val art = ImageView(context)
        val fallback = TextView(context)
        val title = TextView(context)
        val info = TextView(context)
        val badge = TextView(context)
        val score = TextView(context)
        private var current: CatalogFilm? = null
        init {
            orientation = VERTICAL
            setPadding(dp(6), dp(4), dp(6), dp(12))
            val frame = FrameLayout(context).apply {
                background = GradientDrawable(GradientDrawable.Orientation.TL_BR,
                    intArrayOf(Color.rgb(30, 75, 80), Color.rgb(26, 32, 55))).apply { cornerRadius = dp(13).toFloat() }
                clipToOutline = true
            }
            fallback.gravity = Gravity.CENTER
            fallback.textSize = 26f
            fallback.setTextColor(Color.rgb(155, 201, 207))
            fallback.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            frame.addView(fallback, -1, -1)
            art.scaleType = ImageView.ScaleType.CENTER_CROP
            frame.addView(art, -1, -1)
            score.setTextColor(Color.rgb(255,218,102))
            score.textSize = 12f
            score.setTypeface(null, android.graphics.Typeface.BOLD)
            score.setPadding(dp(8), dp(4), dp(8), dp(4))
            score.background = GradientDrawable().apply { setColor(0xc9000000.toInt()); cornerRadius = dp(14).toFloat() }
            frame.addView(score, FrameLayout.LayoutParams(-2, -2, Gravity.END or Gravity.TOP).apply {
                marginEnd = dp(8); topMargin = dp(8)
            })
            badge.setTextColor(Color.WHITE)
            badge.textSize = 12f
            badge.setPadding(dp(7), dp(3), dp(7), dp(3))
            badge.background = GradientDrawable().apply { setColor(0xb0000000.toInt()); cornerRadius = dp(6).toFloat() }
            frame.addView(badge, FrameLayout.LayoutParams(-2, -2, Gravity.END or Gravity.BOTTOM).apply {
                marginEnd = dp(8); bottomMargin = dp(8)
            })
            addView(frame, -1, (this@PosterRows.width - dp(12)) * 3 / 2)
            title.setTextColor(Color.WHITE)
            title.textSize = 16f
            title.setTypeface(null, android.graphics.Typeface.BOLD)
            title.setPadding(0, dp(7), 0, dp(2))
            info.setTextColor(Color.rgb(158, 180, 198))
            info.textSize = 13f
            for (label in listOf(title, info)) {
                if (label == title) label.setLines(2) else label.setSingleLine()
                label.ellipsize = TextUtils.TruncateAt.END
                addView(label, -1, -2)
            }
            setOnClickListener { current?.let(select) }
        }

        fun bind(film: CatalogFilm?) {
            waiting.remove(this)
            current = film
            display(null)
            visibility = if (film == null) INVISIBLE else VISIBLE
            if (film == null) return
            title.text = film.title
            info.text = film.info
            fallback.text = film.title.substring(0, film.title.offsetByCodePoints(0,
                minOf(2, film.title.codePointCount(0, film.title.length))))
            score.text = film.score?.let { "综合 $it" }
            score.visibility = if (film.score == null) GONE else VISIBLE
            badge.text = marks[film.key]?.title
            badge.visibility = if (badge.text.isEmpty()) GONE else VISIBLE
            if (isAttachedToWindow) load()
        }

        fun display(bitmap: Bitmap?) {
            art.setImageBitmap(bitmap)
            fallback.visibility = if (bitmap == null) VISIBLE else GONE
        }

        private fun load() {
            val path = current?.poster ?: return
            client.cachedPoster(path)?.let { display(it); return }
            if (path in failed) return
            waiting[this] = path
            pump()
        }

        override fun onAttachedToWindow() { super.onAttachedToWindow(); load() }
        override fun onDetachedFromWindow() { waiting.remove(this); super.onDetachedFromWindow() }
    }

    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
        val row = convertView as? LinearLayout ?: LinearLayout(context).apply {
            setPadding(dp(10), 0, dp(10), 0)
            repeat(columns) { addView(Cell(), LinearLayout.LayoutParams(0, -2, 1f)) }
        }
        for (i in 0 until columns) (row.getChildAt(i) as Cell).bind(films.getOrNull(position * columns + i))
        return row
    }
}
