// ⭐️ 写真の変換の入口の単体テスト：投稿に額縁を付ける部分（気分フレーム）
package com.yoshidometoru.soramoyou.data.image

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.EditGeometry
import com.yoshidometoru.soramoyou.contract.edit.NormalizedRect
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.FilterId
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/**
 * 額縁が無いときの順序と引数は DefaultImagePipelinePostTest が確かめる（期待は変えていない）。
 * 額縁の絵そのものは端末で、寸法の計算は :contract の MoodFrameLayoutTest で見る。
 */
class DefaultImagePipelineFrameTest {

    private val uri = "content://media/picker/0/photo/7"
    private val codec = FakeImageCodec()

    private fun frame(style: FrameStyle, caption: String = "") = PhotoFrame.of(Mood.CALM, style, caption)

    private fun run(frame: PhotoFrame, edit: PhotoEdit = PhotoEdit.NONE, index: Int = 0) =
        runBlocking { DefaultImagePipeline(codec).preparePost(PickedPhoto(uri, index), edit, frame) }

    private fun ok(result: AppResult<PreparedPostImage>) = assertIs<AppResult.Ok<PreparedPostImage>>(result).value

    @Test
    fun `写真を額縁の中の大きさへ1回で縮め、額縁を付けたら写真を解放し、本体もサムネイルも額縁つきの絵から作る`() {
        codec.size = ImageSize(8000, 6000)

        val image = ok(run(frame(FrameStyle.CLASSIC), PhotoEdit(filter = FilterId.DRAMA)))

        // 額縁を含めた 8800×6800 を長辺 2048 に：写真は 1862×1396、全体は 2048×1583（手計算）
        assertEquals(
            listOf(
                "readSize($uri)",
                "readExifOrientation($uri)",
                "decode($uri, 2)",
                "transform(4000x3000, ${OrientationFix.NONE}, ${ImageSize(1862, 1396)}, drama)",
                "release(4000x3000)",
                "composeFrame(t1:1862x1396, calm_classic, null)",
                "release(t1:1862x1396)",
                "encodeJpeg(f1:2048x1583, 90)",
                "transform(f1:2048x1583, ${OrientationFix.NONE}, ${ImageSize(512, 396)}, null)",
                "encodeJpeg(t2:512x396, 80)",
                "release(t2:512x396)",
                "release(f1:2048x1583)",
            ),
            codec.calls,
        )
        assertEquals(2048 to 1583, image.bodyWidth to image.bodyHeight)
        assertEquals(2, codec.peakLive, "同時に持つ絵は 2 枚まで")
        assertEquals(emptySet(), codec.live)
    }

    @Test
    fun `色は額縁を付ける前の写真にだけ掛ける`() {
        codec.size = ImageSize(1000, 700)
        ok(run(frame(FrameStyle.MATTE, "空"), PhotoEdit(filter = FilterId.WARM)))

        val color = codec.calls.indexOfFirst { it.startsWith("applyColor(t1:1000x700") }
        val compose = codec.calls.indexOf("composeFrame(t1:1000x700, calm_matte, 空)")
        assertTrue(color in 0 until compose, "${codec.calls}")
        assertEquals(1, codec.colorCalls.size)
    }

    @Test
    fun `小さい写真は拡大せず、寸法は額縁を含めた絵のもの`() {
        codec.size = ImageSize(1000, 700)
        val image = ok(run(frame(FrameStyle.CLASSIC, "空")))
        assertEquals(1100 to 950, image.bodyWidth to image.bodyHeight)
        assertEquals(1.0, codec.layouts.single().scale)
    }

    @Test
    fun `額縁の太さは、回転した後の幅で決める`() {
        codec.size = ImageSize(1000, 700)
        codec.orientation = 6
        // 正立は 700×1000。余白は 700 の 5% の 35
        assertEquals(770 to 1070, ok(run(frame(FrameStyle.CLASSIC))).let { it.bodyWidth to it.bodyHeight })
        // さらに利用者が 1 回回すと 1000×700 に戻り、余白は 50
        val turned = ok(run(frame(FrameStyle.CLASSIC), PhotoEdit(geometry = EditGeometry(quarterTurns = 1))))
        assertEquals(1100 to 800, turned.bodyWidth to turned.bodyHeight)
    }

    @Test
    fun `大きな写真を小さく切り抜いても、間引いて読んだ絵より大きくは描かない`() {
        codec.size = ImageSize(8000, 6000)
        val crop = NormalizedRect(left = 0.5, top = 0.5, right = 0.6, bottom = 0.6)
        val image = ok(run(frame(FrameStyle.BOTTOM_BAND), PhotoEdit(geometry = EditGeometry(crop = crop))))

        // 元は 800×600、1/2 に間引いて読んだ絵では 400×300。帯は 800 の 7%＝56 の半分で 28
        assertEquals(0.5, codec.layouts.single().scale, 1e-9)
        assertEquals(400 to 328, image.bodyWidth to image.bodyHeight)
    }

    @Test
    fun `どの段で失敗しても、読めない写真として止め、絵を全て解放する`() {
        val failure = IOException("失敗")
        val setups = listOf<FakeImageCodec.() -> Unit>(
            { composeFailure = failure },
            { applyColorFailure = 1 to failure },
            { transformFailure = 1 to failure },
            { transformFailure = 2 to failure },
            { encodeFailure = 1 to failure },
            { encodeFailure = 2 to failure },
        )
        setups.forEachIndexed { i, setUp ->
            val fake = FakeImageCodec().apply(setUp)
            val result = runBlocking {
                DefaultImagePipeline(fake).preparePost(PickedPhoto(uri, 3), PhotoEdit(filter = FilterId.WARM), frame(FrameStyle.MATTE, "空"))
            }
            assertEquals(AppResult.Err(AppError.ImageUnreadable(3)), result, "$i 番目")
            assertEquals(emptySet(), fake.live, "$i 番目: ${fake.calls}")
        }
    }

    @Test
    fun `額縁を付ける途中の取り消しは、失敗に写さずに伝える`() {
        codec.composeFailure = CancellationException("取り消し")
        assertFailsWith<CancellationException> { run(frame(FrameStyle.CLASSIC)) }
        assertEquals(emptySet(), codec.live)
    }

    @Test
    fun `額縁を含めた本体が5MB以上なら断る`() {
        codec.jpegBytes = ByteArray(5 * 1024 * 1024)
        assertEquals(AppResult.Err(AppError.ImageTooLarge(1, 5L * 1024 * 1024)), run(frame(FrameStyle.CLASSIC), index = 1))
        assertEquals(emptySet(), codec.live)
    }

    @Test
    fun `ひとことの字は、入る中でいちばん大きくし、どれも入らなければ0_8倍`() {
        assertEquals(1.0, captionScale { true })
        assertEquals(0.9, captionScale { it <= 0.9 })
        assertEquals(0.8, captionScale { it <= 0.8 })
        assertEquals(0.8, captionScale { false })
    }
}
