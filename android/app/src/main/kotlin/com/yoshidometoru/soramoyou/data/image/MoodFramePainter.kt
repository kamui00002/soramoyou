// ⭐️ 気分の額縁とひとことを Canvas に描く（気分フレーム）
package com.yoshidometoru.soramoyou.data.image

import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.CaptionBox
import com.yoshidometoru.soramoyou.contract.mood.MoodFrameLayout
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import com.yoshidometoru.soramoyou.ui.theme.MoodFrameColors
import kotlin.math.roundToInt

/**
 * 額縁とひとことを描く。**投稿する写真への焼き込みと、画面のプレビューの両方がこれを使う**（別々に描くと、見本と仕上がりがずれるため）。
 *
 * 写真は描かない。これを描いた後に、呼ぶ側が [MoodFrameLayout.photo] へ写真を重ねる。
 * 位置と寸法は [MoodFrameLayout]、色は [MoodFrameColors] が決める。
 */
internal object MoodFramePainter {

    fun draw(canvas: Canvas, frame: PhotoFrame, layout: MoodFrameLayout) {
        drawBackground(canvas, frame, layout)
        drawLine(canvas, frame, layout)
        drawCaption(canvas, frame, layout)
    }

    private fun drawBackground(canvas: Canvas, frame: PhotoFrame, layout: MoodFrameLayout) {
        val full = RectF(0f, 0f, layout.width.toFloat(), layout.height.toFloat())
        when (frame.style) {
            // 主色が下・終わりの色が上（iOS の仕上がりと同じ向き。ひとことは下にあり、字の色は主色に対して決めている）
            FrameStyle.CLASSIC -> canvas.drawRect(full, vertical(MoodFrameColors.palette(frame.mood).reversed(), full.top, full.bottom))
            FrameStyle.MATTE -> canvas.drawRect(full, solid(MoodFrameColors.matte))
            FrameStyle.BOTTOM_BAND -> {
                canvas.drawRect(full, solid(MoodFrameColors.bandBase))
                layout.plate?.let { plate ->
                    val top = plate.top.toFloat()
                    val bottom = plate.bottom.toFloat()
                    canvas.drawRect(
                        RectF(plate.left.toFloat(), top, plate.right.toFloat(), bottom),
                        vertical(MoodFrameColors.band(frame.mood), top, bottom),
                    )
                }
            }
        }
    }

    private fun drawLine(canvas: Canvas, frame: PhotoFrame, layout: MoodFrameLayout) {
        val paint = solid(MoodFrameColors.line(frame.mood, frame.style)).apply { isAntiAlias = true }
        val width = layout.lineWidth.toFloat()
        val photo = layout.photo
        if (frame.style == FrameStyle.BOTTOM_BAND) {
            val plate = layout.plate ?: return
            canvas.drawRect(RectF(plate.left.toFloat(), plate.top.toFloat(), plate.right.toFloat(), plate.top + width), paint)
            return
        }
        // 線は太さの真ん中を通るので、太さの半分だけ外へ広げると、写真のすぐ外を囲む
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = width
        canvas.drawRect(
            RectF(photo.left - width / 2, photo.top - width / 2, photo.right + width / 2, photo.bottom + width / 2),
            paint,
        )
    }

    /** ひとことを帯の真ん中に書く。字の並びは元の写真の単位で決め、描くときに倍率を掛ける（[CaptionBox] の説明）。 */
    private fun drawCaption(canvas: Canvas, frame: PhotoFrame, layout: MoodFrameLayout) {
        val text = frame.caption ?: return
        val box = layout.caption ?: return
        val plate = layout.plate ?: return
        val lines = captionLayout(text, box, frame)
        canvas.save()
        canvas.translate((plate.left + plate.right) / 2f, (plate.top + plate.bottom) / 2f)
        canvas.scale(layout.scale.toFloat(), layout.scale.toFloat())
        canvas.translate(-lines.width / 2f, -lines.height / 2f)
        lines.draw(canvas)
        canvas.restore()
    }

    /** 2 行までで範囲に入る、いちばん大きい字で組む。いちばん小さい字でも入らなければ、入る行数で切って「…」にする。 */
    private fun captionLayout(text: String, box: CaptionBox, frame: PhotoFrame): StaticLayout {
        val width = box.width.roundToInt().coerceAtLeast(1)
        fun build(scale: Double, maxLines: Int): StaticLayout {
            val paint = captionPaint((box.fontSize * scale).toFloat(), frame)
            return StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
                .setAlignment(Layout.Alignment.ALIGN_CENTER)
                .setIncludePad(false)
                .setMaxLines(maxLines)
                .setEllipsize(TextUtils.TruncateAt.END)
                // 代わりのフォントの字（絵文字など）で行の高さが変わると、入る行数が端末ごとに変わるので、そろえる
                .apply { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) setUseLineSpacingFromFallbacks(false) }
                .build()
        }
        val scale = captionScale { candidate ->
            // 切らずに組んだときの行数と高さで、入るかを見る
            val whole = build(candidate, Int.MAX_VALUE)
            whole.lineCount <= CAPTION_MAX_LINES && whole.height <= box.height
        }
        val two = build(scale, CAPTION_MAX_LINES)
        return if (two.height <= box.height) two else build(scale, 1)
    }

    private fun captionPaint(size: Float, frame: PhotoFrame) =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply {
            textSize = size
            color = MoodFrameColors.caption(frame.mood, frame.style).toArgb()
            typeface = captionTypeface(frame.mood)
            // iOS と同じ薄い影（ぼかし＝字の 12%・下へ 3%・黒 25%）
            setShadowLayer(size * 0.12f, 0f, size * 0.03f, Color.Black.copy(alpha = 0.25f).toArgb())
        }

    /** 切ない・夢幻は明朝、ほかは普通の字（iOS の気分ごとの既定）。太さは 600。太さを選べない Android 8 系は太字にする。 */
    private fun captionTypeface(mood: Mood): Typeface {
        val family = if (mood == Mood.WISTFUL || mood == Mood.DREAMY) Typeface.SERIF else Typeface.DEFAULT
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            Typeface.create(family, 600, false)
        } else {
            Typeface.create(family, Typeface.BOLD)
        }
    }

    private fun solid(color: Color) = Paint().apply { this.color = color.toArgb() }

    /** 上から下へ [colors] を等間隔に並べたグラデーション。 */
    private fun vertical(colors: List<Color>, top: Float, bottom: Float) = Paint().apply {
        isDither = true
        shader = LinearGradient(0f, top, 0f, bottom, colors.map { it.toArgb() }.toIntArray(), null, Shader.TileMode.CLAMP)
    }

    private const val CAPTION_MAX_LINES = 2
}

/** ひとことの字の倍率。大きいほうから試し、[fits] が true になった最初のもの。どれも入らなければ、いちばん小さい 0.8。 */
internal fun captionScale(fits: (Double) -> Boolean): Double = CAPTION_SCALES.firstOrNull(fits) ?: CAPTION_SCALES.last()

private val CAPTION_SCALES = listOf(1.0, 0.95, 0.9, 0.85, 0.8)
