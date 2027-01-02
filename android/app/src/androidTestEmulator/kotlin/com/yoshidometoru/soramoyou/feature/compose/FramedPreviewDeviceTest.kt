// ⭐️ 気分の額縁のプレビューが、投稿する写真の仕上がりと同じに見えることを、端末の本物の Canvas で確かめる（気分フレーム）
package com.yoshidometoru.soramoyou.feature.compose

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Shader
import android.net.Uri
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.EditGeometry
import com.yoshidometoru.soramoyou.contract.edit.NormalizedRect
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.MoodFrameLayout
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import com.yoshidometoru.soramoyou.data.edit.WorkingPhoto
import com.yoshidometoru.soramoyou.data.image.AndroidImageCodec
import com.yoshidometoru.soramoyou.data.image.DefaultEditPreviewRenderer
import com.yoshidometoru.soramoyou.data.image.DefaultImagePipeline
import com.yoshidometoru.soramoyou.data.image.PickedPhoto
import com.yoshidometoru.soramoyou.data.image.PreviewImage
import com.yoshidometoru.soramoyou.data.image.cropPixelSize
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.io.File
import java.lang.reflect.Proxy
import kotlin.math.abs
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Firebase のエミュレータは使わない。 */
@RunWith(AndroidJUnit4::class)
class FramedPreviewDeviceTest {

    @get:Rule
    val rule = createComposeRule()

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val dir = File(context.cacheDir, "framed-preview-device-test").apply { mkdirs() }

    @After
    fun deletePhotos() {
        dir.deleteRecursively()
    }

    /** この試験では呼ばれない送信の窓口。呼ばれたら止まる。 */
    private val noAnalytics = Proxy.newProxyInstance(
        AnalyticsFacade::class.java.classLoader, arrayOf(AnalyticsFacade::class.java),
    ) { _, method, _ -> error("${method.name} が呼ばれた") } as AnalyticsFacade

    @Test
    fun プレビューは_回転と切り抜きをした写真でも_投稿する写真を縮めた絵と同じに見える() = runBlocking {
        // 場所で色が変わる写真（切り抜きの位置や向きがずれると、色の差になって出る）
        val photo = Bitmap.createBitmap(3000, 2000, Bitmap.Config.ARGB_8888)
        val shade = LinearGradient(0f, 0f, 3000f, 2000f, Color.rgb(20, 60, 200), Color.rgb(250, 160, 40), Shader.TileMode.CLAMP)
        Canvas(photo).drawRect(0f, 0f, 3000f, 2000f, Paint().apply { shader = shade })
        val file = File(dir, "sky.png").also { f -> f.outputStream().use { photo.compress(Bitmap.CompressFormat.PNG, 100, it) } }
        val picked = PickedPhoto(Uri.fromFile(file).toString(), 0)
        val codec = AndroidImageCodec(context.contentResolver)
        val edit = PhotoEdit(geometry = EditGeometry(quarterTurns = 1, crop = NormalizedRect(0.1, 0.25, 0.8, 0.9)))

        val base = (DefaultEditPreviewRenderer(codec, noAnalytics).loadBase(picked, 1) as AppResult.Ok).value
        val image = PreviewImage(base.pixels, base.width, base.height, base.sourceWidth, base.sourceHeight)
        val bitmap = requireNotNull(previewImageBitmapOf(image))

        for (style in FrameStyle.entries) for (caption in listOf("", "静かな空に、ひとことを書いて、二行になる長さにする")) {
            val frame = PhotoFrame.of(Mood.WISTFUL, style, caption)
            val preview = framedPreviewOf(bitmap, image, edit.geometry.crop, frame).asAndroidBitmap()
            val prepared = (DefaultImagePipeline(codec).preparePost(picked, edit, frame) as AppResult.Ok).value
            val finished = BitmapFactory.decodeByteArray(prepared.body, 0, prepared.body.size)
            val name = "$style「$caption」"

            assertEquals(name, 1024, maxOf(preview.width, preview.height))
            assertEquals(name, finished.width.toDouble() / finished.height, preview.width.toDouble() / preview.height, 0.005)

            val small = Bitmap.createScaledBitmap(finished, preview.width, preview.height, true)
            val diff = difference(small, preview)
            // 縮め方と JPEG の滲みの分だけ違う
            assertTrue("$name 平均の差 $diff", diff < 4.0)

            // ひとことは面積が小さく、全体の平均では消えても分からない。帯の中だけを、別のひとことの見本との差と比べる
            if (caption.isEmpty()) continue
            val crop = cropPixelSize(image.sourceWidth, image.sourceHeight, edit.geometry.crop)
            val plate = requireNotNull(MoodFrameLayout.of(crop.width, crop.height, style, true, 1024).plate)
            val band = Rect(plate.left, plate.top, plate.right, plate.bottom)
            val other = framedPreviewOf(bitmap, image, edit.geometry.crop, PhotoFrame.of(Mood.WISTFUL, style, "空")).asAndroidBitmap()
            val same = difference(small, preview, band)
            val different = difference(small, other, band)
            assertTrue("$name 帯の差 $same・別のひとこととの差 $different", same < different / 2)
        }
    }

    private var frame by mutableStateOf<PhotoFrame?>(null)

    @Test
    fun 気分を選ぶと見本に額縁が付き_外すと写真だけに戻る() {
        // 真四角の青い写真。マットの余白（白）は左の端から幅の 5% ほどなので、2% の所の色で額縁の有無が分かる
        val blue = PreviewImage(IntArray(200 * 200) { Color.BLUE }, 200, 200)
        rule.setContent {
            EditedPhotoPreview(
                photos = listOf(EditingPhoto(WorkingPhoto(uri = "file:///dummy.jpg", relativeFile = null, capturedAt = null))),
                previews = mapOf(0 to blue),
                pagerState = rememberPagerState(pageCount = { 1 }),
                modifier = Modifier.fillMaxWidth(),
                frame = frame,
            )
        }
        val photo = rule.onNodeWithContentDescription(context.getString(R.string.compose_photo_description, 1))
        fun edgeIsPhoto(): Boolean {
            val shot = photo.captureToImage().asAndroidBitmap()
            val color = shot.getPixel(shot.width / 50, shot.height / 2)
            return Color.blue(color) > 200 && Color.red(color) < 60
        }
        rule.waitUntil(5_000) { edgeIsPhoto() }

        frame = PhotoFrame.of(Mood.CALM, FrameStyle.MATTE, "")
        rule.waitUntil(5_000) { !edgeIsPhoto() }

        frame = null
        rule.waitUntil(5_000) { edgeIsPhoto() }
    }

    /** [area] の中の、3 色の差の平均（0〜255）。 */
    private fun difference(a: Bitmap, b: Bitmap, area: Rect = Rect(0, 0, a.width, a.height)): Double {
        val size = area.width() * area.height()
        val left = IntArray(size).also { a.getPixels(it, 0, area.width(), area.left, area.top, area.width(), area.height()) }
        val right = IntArray(size).also { b.getPixels(it, 0, area.width(), area.left, area.top, area.width(), area.height()) }
        var sum = 0L
        for (i in 0 until size) {
            sum += abs(Color.red(left[i]) - Color.red(right[i])) + abs(Color.green(left[i]) - Color.green(right[i])) +
                abs(Color.blue(left[i]) - Color.blue(right[i]))
        }
        return sum / (size * 3.0)
    }
}
