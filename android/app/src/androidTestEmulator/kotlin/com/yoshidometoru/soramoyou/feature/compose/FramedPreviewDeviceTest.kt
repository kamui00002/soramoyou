// ⭐️ 気分の額縁のプレビューが、投稿する写真の仕上がりと同じに見えることを、端末の本物の Canvas で確かめる（気分フレーム）
package com.yoshidometoru.soramoyou.feature.compose

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.net.Uri
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.EditGeometry
import com.yoshidometoru.soramoyou.contract.edit.NormalizedRect
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import com.yoshidometoru.soramoyou.data.image.AndroidImageCodec
import com.yoshidometoru.soramoyou.data.image.DefaultEditPreviewRenderer
import com.yoshidometoru.soramoyou.data.image.DefaultImagePipeline
import com.yoshidometoru.soramoyou.data.image.PickedPhoto
import com.yoshidometoru.soramoyou.data.image.PreviewImage
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.io.File
import java.lang.reflect.Proxy
import kotlin.math.abs
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Firebase のエミュレータは使わない。 */
@RunWith(AndroidJUnit4::class)
class FramedPreviewDeviceTest {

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
        }
    }

    /** 3 色の差の平均（0〜255）。 */
    private fun difference(a: Bitmap, b: Bitmap): Double {
        val size = a.width * a.height
        val left = IntArray(size).also { a.getPixels(it, 0, a.width, 0, 0, a.width, a.height) }
        val right = IntArray(size).also { b.getPixels(it, 0, b.width, 0, 0, b.width, b.height) }
        var sum = 0L
        for (i in 0 until size) {
            sum += abs(Color.red(left[i]) - Color.red(right[i])) + abs(Color.green(left[i]) - Color.green(right[i])) +
                abs(Color.blue(left[i]) - Color.blue(right[i]))
        }
        return sum / (size * 3.0)
    }
}
