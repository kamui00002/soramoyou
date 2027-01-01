// ⭐️ 額縁の寸法の単体テスト（気分フレーム）
package com.yoshidometoru.soramoyou.contract.mood

import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.FrameStyle.BOTTOM_BAND
import com.yoshidometoru.soramoyou.contract.model.FrameStyle.CLASSIC
import com.yoshidometoru.soramoyou.contract.model.FrameStyle.MATTE
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値の出どころは 2 つ：
 * - 絵の大きさ：iOS の `ImageCompositor.composeToUIImage` を Mac（Catalyst）で動かし、できた絵の画素数を読んだ値（2027-01-02）。
 * - 帯・線・写真の位置：iOS の仕上がりは位置が崩れているので、決めた形の式から手で出した値。
 */
class MoodFrameLayoutTest {

    private fun layout(w: Int, h: Int, style: FrameStyle, caption: Boolean, max: Int = 2048, maxScale: Double = 1.0) =
        MoodFrameLayout.of(w, h, style, caption, max, maxScale)

    private fun sizeOf(l: MoodFrameLayout) = l.width to l.height

    @Test
    fun `絵の大きさは、端数の出ない組ではiOSの仕上がりと同じ`() {
        // 写真の幅・高さ → クラシック（なし・あり）・マット（なし・あり）・バンド（なし・あり）の、iOS の仕上がりの画素数
        val ios = mapOf(
            (1000 to 700) to listOf(1100 to 800, 1100 to 950, 1120 to 820, 1120 to 990, 1000 to 770, 1000 to 880),
            (300 to 200) to listOf(340 to 240, 340 to 304, 348 to 248, 348 to 320, 300 to 221, 300 to 280),
            (100 to 100) to listOf(140 to 140, 140 to 204, 148 to 148, 148 to 220, 100 to 107, 100 to 180),
            (1500 to 2000) to listOf(1650 to 2150, 1650 to 2375, 1680 to 2180, 1680 to 2435, 1500 to 2105, 1500 to 2270),
            (400 to 1000) to listOf(440 to 1040, 440 to 1104, 448 to 1048, 448 to 1120, 400 to 1028, 400 to 1080),
            (4000 to 3000) to listOf(4400 to 3400, 4400 to 4000, 4480 to 3480, 4480 to 4160, 4000 to 3280, 4000 to 3720),
        )
        for ((photo, sizes) in ios) {
            val actual = FrameStyle.entries.flatMap { style ->
                listOf(false, true).map { sizeOf(layout(photo.first, photo.second, style, it, max = 10_000)) }
            }
            assertEquals(sizes, actual, "写真 $photo")
        }
    }

    @Test
    fun `端数の出る組は四捨五入し、切り上げのiOSとの差は1画素まで`() {
        // (写真, 形, ひとこと) → (この決まりで手計算した値, iOS の仕上がりの画素数)
        val cases = listOf(
            Triple(1010 to 700, MATTE to true, (1131 to 993) to (1132 to 993)),      // 1131.2 × 992.9
            Triple(1010 to 700, MATTE to false, (1131 to 821) to (1132 to 822)),     // 1131.2 × 821.2
            Triple(1010 to 700, CLASSIC to true, (1111 to 953) to (1111 to 953)),    // 1111 × 952.5
            Triple(1234 to 777, CLASSIC to false, (1357 to 900) to (1358 to 901)),   // 1357.4 × 900.4
            Triple(1234 to 777, BOTTOM_BAND to false, (1234 to 863) to (1234 to 864)), // 863.38
            Triple(320 to 240, BOTTOM_BAND to false, (320 to 262) to (320 to 263)),  // 262.4
            Triple(333 to 500, BOTTOM_BAND to false, (333 to 523) to (333 to 524)),  // 523.31
        )
        for ((photo, kind, sizes) in cases) {
            val (expected, ios) = sizes
            val actual = sizeOf(layout(photo.first, photo.second, kind.first, kind.second))
            assertEquals(expected, actual, "$photo $kind")
            assertTrue(ios.first - actual.first in 0..1 && ios.second - actual.second in 0..1, "$photo $kind: iOS=$ios Android=$actual")
        }
    }

    @Test
    fun `写真は余白の内側、帯は写真のすぐ下、字は帯の中`() {
        val classic = layout(1000, 700, CLASSIC, true)
        assertEquals(PixelRect(50, 50, 1050, 750), classic.photo)
        assertEquals(PixelRect(50, 750, 1050, 900), classic.plate)
        assertEquals(5.5, classic.lineWidth, 1e-9)
        assertCaption(880.0, 102.0, 50.0, classic)

        val matte = layout(1000, 700, MATTE, true)
        assertEquals(PixelRect(60, 60, 1060, 760), matte.photo)
        assertEquals(PixelRect(60, 760, 1060, 930), matte.plate)
        assertEquals(6.72, matte.lineWidth, 1e-9)
        assertCaption(880.0, 115.6, 50.0, matte)

        val band = layout(1000, 700, BOTTOM_BAND, true)
        assertEquals(PixelRect(0, 0, 1000, 700), band.photo)
        assertEquals(PixelRect(0, 700, 1000, 880), band.plate)
        assertEquals(8.0, band.lineWidth, 1e-9)
        assertCaption(880.0, 122.4, 50.0, band)
    }

    @Test
    fun `ひとことが無ければ、クラシックとマットに帯は無く、バンドは細い帯だけ`() {
        assertNull(layout(1000, 700, CLASSIC, false).plate)
        assertNull(layout(1000, 700, MATTE, false).plate)
        assertEquals(PixelRect(0, 700, 1000, 770), layout(1000, 700, BOTTOM_BAND, false).plate)
        FrameStyle.entries.forEach { assertNull(layout(1000, 700, it, false).caption) }
    }

    @Test
    fun `小さい写真では、余白・帯・線・字に下限がある`() {
        val classic = layout(300, 200, CLASSIC, true)
        assertEquals(PixelRect(20, 20, 320, 220), classic.photo)
        assertEquals(PixelRect(20, 220, 320, 284), classic.plate)
        assertEquals(3.0, classic.lineWidth, 1e-9)
        assertCaption(264.0, 43.52, 16.0, classic)
        assertEquals(3.0, layout(300, 200, MATTE, true).lineWidth, 1e-9)
        assertEquals(4.0, layout(300, 200, BOTTOM_BAND, true).lineWidth, 1e-9)
    }

    @Test
    fun `大きい写真は、額縁を含めた長辺を上限に合わせて全体を同じ倍率で縮める`() {
        val classic = layout(4000, 3000, CLASSIC, false)
        assertEquals(2048.0 / 4400, classic.scale, 1e-12)
        assertEquals(2048 to 1583, sizeOf(classic)) // 3400 × 0.46545… = 1582.5
        assertEquals(PixelRect(93, 93, 1955, 1489), classic.photo)
        assertEquals(10.24, classic.lineWidth, 1e-9) // 22 × 0.46545…

        val band = layout(4000, 3000, BOTTOM_BAND, true)
        assertEquals(2048 to 1905, sizeOf(band)) // 3720 × 0.512 = 1904.64
        assertEquals(PixelRect(0, 0, 2048, 1536), band.photo)
        assertEquals(PixelRect(0, 1536, 2048, 1905), band.plate)
        // 字の範囲は倍率を掛ける前の単位のまま
        assertCaption(3520.0, 489.6, 200.0, band)
    }

    @Test
    fun `どの大きさでも、長辺は上限を超えず、写真と帯の間に隙間が無い`() {
        for (w in listOf(1, 7, 333, 999, 2047, 2048, 2049, 3024, 4032, 6048, 8064, 20_000)) {
            for (h in listOf(1, 11, 501, 1999, 2048, 3024, 4032, 8064, 20_000)) {
                for (style in FrameStyle.entries) for (caption in listOf(false, true)) for (max in listOf(256, 1080, 2048)) {
                    val l = layout(w, h, style, caption, max)
                    val name = "$w×$h $style $caption $max → $l"
                    assertTrue(maxOf(l.width, l.height) <= max, name)
                    assertTrue(l.photo.width >= 1 && l.photo.height >= 1, name)
                    assertTrue(l.photo.left >= 0 && l.photo.right <= l.width && l.photo.bottom <= l.height, name)
                    l.plate?.let {
                        assertEquals(l.photo.bottom, it.top, name)
                        assertTrue(it.height >= 1 && it.bottom <= l.height, name)
                    }
                }
            }
        }
    }

    @Test
    fun `プレビューは倍率が違うだけで、字の範囲は仕上がりと同じ`() {
        val full = layout(4032, 3024, CLASSIC, true)
        val preview = layout(4032, 3024, CLASSIC, true, max = 1080)
        assertEquals(full.caption, preview.caption)
        assertEquals(1080, maxOf(preview.width, preview.height))
    }

    @Test
    fun `倍率の上限があれば、それより大きくしない`() {
        val l = layout(1000, 700, BOTTOM_BAND, false, maxScale = 0.5)
        assertEquals(0.5, l.scale)
        assertEquals(PixelRect(0, 0, 500, 350), l.photo)
    }

    @Test
    fun `0以下の寸法では作れない`() {
        assertFailsWith<IllegalArgumentException> { layout(0, 10, CLASSIC, true) }
        assertFailsWith<IllegalArgumentException> { layout(10, -1, CLASSIC, true) }
        assertFailsWith<IllegalArgumentException> { layout(10, 10, CLASSIC, true, max = 0) }
        assertFailsWith<IllegalArgumentException> { layout(10, 10, CLASSIC, true, maxScale = 0.0) }
    }

    private fun assertCaption(width: Double, height: Double, fontSize: Double, layout: MoodFrameLayout) {
        val box = requireNotNull(layout.caption)
        assertEquals(width, box.width, 1e-9)
        assertEquals(height, box.height, 1e-9)
        assertEquals(fontSize, box.fontSize, 1e-9)
    }
}
