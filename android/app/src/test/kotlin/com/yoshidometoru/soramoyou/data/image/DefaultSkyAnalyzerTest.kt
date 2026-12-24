// ⭐️ 空の自動判定の部品の単体テスト（Kiro android-sky-analysis タスク 4・要件 1.8・5.1〜5.3）
package com.yoshidometoru.soramoyou.data.image

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.EditGeometry
import com.yoshidometoru.soramoyou.contract.edit.EditTool
import com.yoshidometoru.soramoyou.contract.edit.NormalizedRect
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.edit.ToolValues
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlinx.coroutines.runBlocking

/**
 * 式そのものは :contract のテストが見る。ここでは、部品のつなぎ方・一部だけの失敗・取り消し・記録を見る。
 *
 * 陽性対照：`attempt` の CancellationException の行を外す → 「取り消しは失敗に写さず」が赤。
 */
class DefaultSkyAnalyzerTest {
    private val analytics = RecordingAnalytics()
    private val photo = PickedPhoto("content://photo/SECRET-PLACE", 0)

    /** 一面の空色の 4×4 */
    private val sky = EditedPixelsLoader { _, _, _ -> AppResult.Ok(PreviewBase(IntArray(16) { 0xFF5090F0.toInt() }, 4, 4)) }

    private fun contexts() = analytics.errors.map { it.context }

    @Test
    fun `編集を掛けた長辺512の絵から、種類・主な色・色温度を求める`() = runBlocking {
        val asked = mutableListOf<Triple<PickedPhoto, PhotoEdit, Int>>()
        val edit = PhotoEdit(tools = ToolValues.NONE.with(EditTool.EXPOSURE, 10))
        val analyzer = DefaultSkyAnalyzer({ p, e, longEdge -> asked += Triple(p, e, longEdge); sky.loadEdited(p, e, longEdge) }, analytics)

        val result = analyzer.analyze(photo, edit, TimeOfDay.EVENING)

        assertEquals(listOf(Triple(photo, edit, 512)), asked)
        assertEquals(SkyType.CLEAR, result.classification?.type)
        assertEquals(listOf("#5090F0"), result.colors)
        assertNotNull(result.colorTemperature)
        assertEquals(emptyList(), analytics.errors)
    }

    @Test
    fun `時間帯をそのまま種類の式に渡す`() = runBlocking {
        val seen = mutableListOf<TimeOfDay?>()
        val analyzer = DefaultSkyAnalyzer(sky, analytics, classify = { _, time -> seen += time; error("値は使わない") })
        analyzer.analyze(photo, PhotoEdit.NONE, TimeOfDay.MORNING)
        analyzer.analyze(photo, PhotoEdit.NONE, null)
        assertEquals(listOf(TimeOfDay.MORNING, null), seen)
    }

    @Test
    fun `画像を読めなければ全部nullにし、画像の段階として1回だけ記録する`() = runBlocking {
        val analyzer = DefaultSkyAnalyzer({ _, _, _ -> AppResult.Err(AppError.ImageUnreadable(0)) }, analytics)
        assertEquals(SkyAnalysis.NONE, analyzer.analyze(photo, PhotoEdit.NONE, null))
        assertEquals(listOf(RecordingAnalytics.LoggedError(AppError.ImageUnreadable(0), "SkyAnalyzer.analyze.image")), analytics.errors)
    }

    @Test
    fun `1つの計算だけが失敗したら、その項目だけをnullにして残りを返し、写真の場所と例外の本文を記録しない`() = runBlocking {
        val boom = "壊れた SECRET-PLACE"
        val colors = DefaultSkyAnalyzer(sky, analytics, colorsOf = { throw IOException(boom) }).analyze(photo, PhotoEdit.NONE, null)
        assertNull(colors.colors)
        assertNotNull(colors.classification)
        assertNotNull(colors.colorTemperature)

        val temperature = DefaultSkyAnalyzer(sky, analytics, temperatureOf = { throw IOException(boom) }).analyze(photo, PhotoEdit.NONE, null)
        assertNull(temperature.colorTemperature)
        assertNotNull(temperature.classification)
        assertNotNull(temperature.colors)

        val type = DefaultSkyAnalyzer(sky, analytics, classify = { _, _ -> throw IOException(boom) }).analyze(photo, PhotoEdit.NONE, null)
        assertNull(type.classification)
        assertNotNull(type.colors)
        assertNotNull(type.colorTemperature)

        assertEquals(
            listOf("SkyAnalyzer.analyze.colors", "SkyAnalyzer.analyze.color_temperature", "SkyAnalyzer.analyze.sky_type"),
            contexts(),
        )
        assertFalse("SECRET-PLACE" in analytics.errors.toString())
    }

    @Test
    fun `取り消しは失敗に写さず、そのまま伝えて記録しない`() {
        assertFailsWith<CancellationException> {
            runBlocking { DefaultSkyAnalyzer({ _, _, _ -> throw CancellationException("取り消し") }, analytics).analyze(photo, PhotoEdit.NONE, null) }
        }
        assertFailsWith<CancellationException> {
            runBlocking { DefaultSkyAnalyzer(sky, analytics, colorsOf = { throw CancellationException("取り消し") }).analyze(photo, PhotoEdit.NONE, null) }
        }
        assertEquals(emptyList(), analytics.errors)
    }

    // ── 編集を全て掛けた画素（DefaultEditPreviewRenderer.loadEdited。タスク 4.1） ──

    @Test
    fun `loadEditedは、向き・回転・切り抜き・縮小・色を下書きの見本と同じ順で掛けて画素を返し、画像を解放する`() = runBlocking {
        val codec = FakeImageCodec().apply { size = ImageSize(4000, 3000) }
        val crop = NormalizedRect(0.25, 0.5, 1.0, 1.0)
        val edit = PhotoEdit(tools = ToolValues.NONE.with(EditTool.EXPOSURE, 50), geometry = EditGeometry(quarterTurns = 1, crop = crop))

        val base = assertIs<AppResult.Ok<PreviewBase>>(DefaultEditPreviewRenderer(codec, analytics).loadEdited(photo, edit, 512)).value

        // 4000 を 1/4 で 1000（1/8 では 500 で 512 を下回る）。回転で 750×1000、切り抜きで 563×500、長辺 512 へ縮める
        assertEquals("decode(${photo.uri}, 4)", codec.calls[2])
        assertEquals(
            listOf("transform", "release", "applyColor", "readPixels", "release"),
            codec.calls.drop(3).map { it.substringBefore("(") },
        )
        assertEquals(crop, codec.colorCalls.single().frame)
        assertEquals(512, maxOf(base.width, base.height))
        assertEquals(base.width * base.height, base.pixels.size)
        assertEquals(emptySet(), codec.live)
    }

    @Test
    fun `loadEditedは、読めなければImageUnreadableを返し、自分では記録せず、画像を全て解放する`() = runBlocking {
        val codec = FakeImageCodec().apply { readPixelsFailure = 1 to IOException("読めない") }
        assertEquals(
            AppResult.Err(AppError.ImageUnreadable(0)),
            DefaultEditPreviewRenderer(codec, analytics).loadEdited(photo, PhotoEdit.NONE, 512),
        )
        assertEquals(emptySet(), codec.live)
        assertEquals(emptyList(), analytics.errors)
    }
}
