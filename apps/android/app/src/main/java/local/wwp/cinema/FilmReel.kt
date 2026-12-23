package local.wwp.cinema

import android.content.Context
import android.graphics.*
import android.view.View
import android.view.animation.LinearInterpolator
import android.view.animation.RotateAnimation
import android.animation.ValueAnimator

internal class FilmReel(context: Context) : View(context) {
    private val steel = LinearGradient(-26f, -28f, 24f, 27f,
        intArrayOf(0xff72787c.toInt(), Color.WHITE, 0xff889396.toInt(), 0xffe2ebec.toInt()),
        null, Shader.TileMode.CLAMP)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val disc = Path().apply {
        fillType = Path.FillType.EVEN_ODD
        addCircle(0f, 0f, 27f, Path.Direction.CW)
        repeat(5) {
            val a = Math.toRadians(it * 72.0 - 90)
            addCircle(16f * Math.cos(a).toFloat(), 16f * Math.sin(a).toFloat(), 6.6f, Path.Direction.CW)
        }
    }
    private val turn = RotateAnimation(0f, 360f, 1, .5f, 1, .5f).apply {
        duration = 2400
        repeatCount = -1
        interpolator = LinearInterpolator()
    }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (isVisible && ValueAnimator.areAnimatorsEnabled()) startAnimation(turn) else clearAnimation()
    }

    override fun onDetachedFromWindow() {
        clearAnimation()
        super.onDetachedFromWindow()
    }

    override fun onDraw(canvas: Canvas) {
        canvas.save()
        canvas.translate(width / 2f, height / 2f)
        canvas.scale(width / 62f, height / 62f)
        paint.style = Paint.Style.FILL
        paint.color = 0xff101719.toInt()
        canvas.drawCircle(0f, 0f, 30f, paint)
        paint.shader = steel
        canvas.drawPath(disc, paint)
        paint.shader = null
        canvas.drawCircle(0f, 0f, 8f, paint)
        paint.color = 0xff30ddc8.toInt()
        canvas.drawCircle(0f, 0f, 3f, paint)
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 2f
        canvas.drawArc(-29f, -29f, 29f, 29f, -90f, 68f, false, paint)
        canvas.restore()
    }
}
