// ⭐️ 気分の額縁とひとことを、端末の本物の Canvas で描いて確かめる（気分フレーム）
package com.yoshidometoru.soramoyou.data.image

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.MoodFrameLayout
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** JVM の単体テストでは Canvas が動かないので、描いた画素はここで見る。Firebase のエミュレータは使わない。 */
@RunWith(AndroidJUnit4::class)
class MoodFramePainterDeviceTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val dir = File(context.cacheDir, "mood-frame-device-test").apply { mkdirs() }

    @After
    fun deletePhotos() {
        dir.deleteRecursively()
    }

    /** 額縁だけを描いた絵（写真の所は塗らない）。 */
    private fun draw(frame: PhotoFrame, width: Int = 1000, height: Int = 700, max: Int = 2048): Pair<MoodFrameLayout, Bitmap> {
        val layout = MoodFrameLayout.of(width, height, frame.style, frame.caption != null, max)
        val bitmap = Bitmap.createBitmap(layout.width, layout.height, Bitmap.Config.ARGB_8888)
        MoodFramePainter.draw(Canvas(bitmap), frame, layout)
        return layout to bitmap
    }

    private fun assertColor(name: String, expected: Int, actual: Int, tolerance: Int = 3) {
        val close = listOf<(Int) -> Int>(Color::red, Color::green, Color::blue).all { abs(it(expected) - it(actual)) <= tolerance }
        assertTrue("$name: 期待 #%08X 実際 #%08X".format(expected, actual), close)
    }

    /** [frame] のひとことがある絵と無い絵を比べ、違う画素の上下左右の端（字と影の範囲）を、帯の中の位置で返す。 */
    private fun inkBounds(frame: PhotoFrame, width: Int = 1000, height: Int = 700, max: Int = 2048): IntArray {
        val (layout, with) = draw(frame, width, height, max)
        // 同じ寸法の計算のまま、字だけを抜いて描く
        val without = Bitmap.createBitmap(layout.width, layout.height, Bitmap.Config.ARGB_8888)
        MoodFramePainter.draw(Canvas(without), PhotoFrame.of(frame.mood, frame.style, ""), layout)
        val bounds = intArrayOf(Int.MAX_VALUE, Int.MAX_VALUE, -1, -1)
        for (y in 0 until layout.height) for (x in 0 until layout.width) {
            if (with.getPixel(x, y) != without.getPixel(x, y)) {
                bounds[0] = minOf(bounds[0], x); bounds[1] = minOf(bounds[1], y)
                bounds[2] = maxOf(bounds[2], x + 1); bounds[3] = maxOf(bounds[3], y + 1)
            }
        }
        return bounds
    }

    @Test
    fun 入口から通しで_写真は額縁の内側にそのまま残り_寸法は額縁を含めた絵のもの() = runBlocking {
        val green = Color.rgb(0, 153, 0)
        val photo = Bitmap.createBitmap(1000, 700, Bitmap.Config.ARGB_8888).apply { eraseColor(green) }
        val file = File(dir, "green.png").also { f -> f.outputStream().use { photo.compress(Bitmap.CompressFormat.PNG, 100, it) } }
        val codec = AndroidImageCodec(context.contentResolver)
        for (style in FrameStyle.entries) {
            val frame = PhotoFrame.of(Mood.CALM, style, "空")
            val result = DefaultImagePipeline(codec).preparePost(PickedPhoto(Uri.fromFile(file).toString(), 0), PhotoEdit.NONE, frame)
            val prepared = (result as? AppResult.Ok)?.value ?: error("変換できない: $result")
            val layout = MoodFrameLayout.of(1000, 700, style, true, 2048)
            val body = BitmapFactory.decodeByteArray(prepared.body, 0, prepared.body.size)
            assertEquals("$style", layout.width to layout.height, body.width to body.height)
            val p = layout.photo
            // JPEG の滲みを避けて、端から 16 画素内側を見る
            for ((x, y) in listOf(p.left + 16 to p.top + 16, p.right - 17 to p.top + 16, p.left + 16 to p.bottom - 17, p.right - 17 to p.bottom - 17)) {
                assertColor("$style 写真の隅 ($x, $y)", green, body.getPixel(x, y), tolerance = 6)
            }
            val thumbnail = BitmapFactory.decodeByteArray(prepared.thumbnail, 0, prepared.thumbnail.size)
            assertEquals("$style サムネイルも額縁つき", 512, maxOf(thumbnail.width, thumbnail.height))
            assertEquals("$style", layout.width.toDouble() / layout.height, thumbnail.width.toDouble() / thumbnail.height, 0.01)
        }
    }

    @Test
    fun 額縁の線と帯の色が決めた所にある() {
        // クラシック：下が主色・上が終わりの色。線は白 90%
        draw(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, "")).let { (l, b) ->
            assertColor("上の端", Color.rgb(99, 148, 237), b.getPixel(5, 0))
            assertColor("下の端", Color.rgb(173, 217, 230), b.getPixel(5, l.height - 1))
            assertTrue("写真の上の線は白い", Color.red(b.getPixel(500, l.photo.top - 3)) > 225)
            assertTrue("写真の下の線は白い", Color.red(b.getPixel(500, l.photo.bottom + 2)) > 225)
        }
        // マット：余白は白 98%、線は主色
        draw(PhotoFrame.of(Mood.DIGNIFIED, FrameStyle.MATTE, "")).let { (l, b) ->
            assertColor("余白", Color.rgb(250, 250, 250), b.getPixel(5, 5))
            assertColor("写真の左の線", Color.rgb(49, 61, 97), b.getPixel(l.photo.left - 3, 300), tolerance = 4)
        }
        // バンド：上辺に主色の線、下へ行くほど濃い色（主色の 45% の 90%）
        draw(PhotoFrame.of(Mood.UPLIFTED, FrameStyle.BOTTOM_BAND, "")).let { (l, b) ->
            val plate = requireNotNull(l.plate)
            assertColor("上辺の線", Color.rgb(255, 217, 153), b.getPixel(500, plate.top + 3))
            assertColor("線のすぐ下は暗い", Color.rgb(25, 21, 15), b.getPixel(500, plate.top + 9), tolerance = 26)
            assertColor("下の端", Color.rgb(103, 88, 62), b.getPixel(500, plate.bottom - 1), tolerance = 6)
        }
    }

    @Test
    fun 線は写真のすぐ外から始まり_写真に重ならない() {
        // クラシックの線は 5.5 画素・マットは 6.72 画素。写真の端のすぐ外は線の色で、すぐ内側は余白と同じ塗りのまま
        for ((style, mood) in listOf(FrameStyle.CLASSIC to Mood.DIGNIFIED, FrameStyle.MATTE to Mood.DIGNIFIED)) {
            val (l, b) = draw(PhotoFrame.of(mood, style, "空"))
            val p = l.photo
            val x = (p.left + p.right) / 2
            val y = (p.top + p.bottom) / 2
            fun bright(px: Int, py: Int) = Color.red(b.getPixel(px, py))
            // クラシックは暗い塗りに白い線、マットは白い余白に暗い線
            val isLine: (Int) -> Boolean = if (style == FrameStyle.CLASSIC) ({ it > 200 }) else ({ it < 80 })
            val outside = listOf(bright(x, p.top - 2), bright(x, p.bottom + 1), bright(p.left - 2, y), bright(p.right + 1, y))
            val inside = listOf(bright(x, p.top + 1), bright(x, p.bottom - 2), bright(p.left + 1, y), bright(p.right - 2, y))
            assertTrue("$style すぐ外は線: $outside", outside.all(isLine))
            assertTrue("$style すぐ内側は線でない: $inside", inside.none(isLine))
        }
    }

    @Test
    fun ひとことは帯の中の真ん中にあり_40文字でもはみ出さない() {
        for (style in FrameStyle.entries) for (mood in listOf(Mood.CALM, Mood.WISTFUL)) {
            for (text in listOf("空", "静かな空に、ひとことを", "空".repeat(40), "a".repeat(40), "Hello sky, hello clouds and sunshine :)")) {
                for ((w, h) in listOf(1000 to 700, 300 to 200)) {
                    val frame = PhotoFrame.of(mood, style, text)
                    val plate = requireNotNull(MoodFrameLayout.of(w, h, style, true, 2048).plate)
                    val (left, top, right, bottom) = inkBounds(frame, w, h)
                    val name = "$style $mood ${text.take(6)} $w: [$left, $top, $right, $bottom] 帯 $plate"
                    assertTrue("字が書かれている $name", right > left)
                    assertTrue("はみ出さない $name", left >= plate.left && right <= plate.right && top >= plate.top && bottom <= plate.bottom)
                    assertTrue("左右の真ん中 $name", abs((left + right) - (plate.left + plate.right)) <= plate.width * 0.06)
                }
            }
        }
    }

    @Test
    fun 全角40文字は2行に収まり_最後の字まで出る() {
        // 2 行になる（字の範囲が 1 行の高さより十分高い）。40 文字目だけを変えると絵が変わる＝「…」で消えていない
        val forty = "空".repeat(39)
        val one = inkBounds(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, "空"))
        val two = inkBounds(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, forty + "空"))
        assertTrue("1 行 ${one.toList()}・40 文字 ${two.toList()}", two[3] - two[1] > (one[3] - one[1]) * 1.4)
        val a = draw(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, forty + "空")).second
        val b = draw(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, forty + "朝")).second
        assertTrue("40 文字目が出ていない", !a.sameAs(b))
    }

    @Test
    fun 小さなプレビューでも_字の位置と行の数は仕上がりと同じ() {
        for (text in listOf("静かな空に、ひとことを", "空".repeat(40))) {
            val frame = PhotoFrame.of(Mood.WISTFUL, FrameStyle.MATTE, text)
            val full = inkBounds(frame, 4000, 3000, 2048)
            val small = inkBounds(frame, 4000, 3000, 512)
            full.zip(small).forEach { (f, s) -> assertEquals("${full.toList()} ${small.toList()}", f / 4.0, s.toDouble(), 3.0) }
        }
    }
}
