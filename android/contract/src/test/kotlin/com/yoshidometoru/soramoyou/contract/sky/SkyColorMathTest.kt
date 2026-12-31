// ⭐️ 平均の色・主な色・色温度の単体テスト（Kiro android-sky-analysis タスク 2.1・要件 2.1〜2.3・8.1・8.2・8.5）
package com.yoshidometoru.soramoyou.contract.sky

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * 期待値は iOS の Swift の式を動かして得た値（[SkyGolden]）。
 *
 * 陽性対照（壊す場所は SkyColorMath.kt）：平均を線形にせず sRGB のまま取る → 「白と黒が半分ずつなら188」が赤。
 */
class SkyColorMathTest {
    private val black = SkyRgb(0, 0, 0)
    private val white = SkyRgb(255, 255, 255)

    @Test
    fun `白と黒が半分ずつなら188`() {
        // iOS の CIAreaAverage の実測。sRGB のまま平均すると 128 になる
        val half = pixelsOf(100, 100) { x, _ -> if (x < 50) black else white }
        assertEquals(SkyRgb(188, 188, 188), SkyColorMath.average(half, 0, 100, 0, 100))
    }

    @Test
    fun `1色の範囲の平均は元の色のまま`() {
        for (v in 0..255) {
            val color = SkyRgb(v, 255 - v, v / 2)
            assertEquals(color, SkyColorMath.average(pixelsOf(3, 3) { _, _ -> color }, 0, 3, 0, 3))
        }
    }

    @Test
    fun `平均は指定した範囲だけを見る`() {
        val image = pixelsOf(4, 4) { x, y -> if (x in 1..2 && y in 1..2) SkyRgb(10, 20, 30) else white }
        assertEquals(SkyRgb(10, 20, 30), SkyColorMath.average(image, 1, 3, 1, 3))
    }

    @Test
    fun `区画は左の列から、列の中は下から上へ並ぶ`() {
        // 1 画素＝1 区画。赤＝列、緑＝行（上が 0）
        val image = pixelsOf(4, 4) { x, y -> SkyRgb(x, y, 0) }
        assertEquals(
            (0..3).flatMap { x -> (3 downTo 0).map { y -> SkyRgb(x, y, 0) } },
            SkyColorMath.cellAverages(image, 4, 4),
        )
    }

    @Test
    fun `区画の境目は切り捨ての整数で、下端より下は見ない`() {
        // 幅 7 を 5 に分けると 0,1,2,4,5,7。3 列目（添字 2）は x=2..3
        val image = pixelsOf(7, 10) { x, y -> if (y >= 5) white else SkyRgb(x * 10, 0, 0) }
        val top = SkyColorMath.cellAverages(image, 5, 5)
        assertEquals(25, top.size)
        assertEquals(listOf(0, 10, 40), listOf(top[0].r, top[5].r, top[15].r))
        assertEquals(SkyColorMath.average(image, 2, 4, 0, 1), top[10])
    }

    @Test
    fun `小さい絵で空の区画は数えない`() {
        assertEquals(1, SkyColorMath.cellAverages(pixelsOf(1, 1) { _, _ -> white }, 1, 5).size)
        assertEquals(6, SkyColorMath.cellAverages(pixelsOf(2, 3) { _, _ -> white }, 3, 5).size)
        assertEquals(listOf("#FFFFFF"), SkyColorMath.dominantColors(pixelsOf(1, 1) { _, _ -> white }))
    }

    @Test
    fun `主な色はiOSの式と同じ色を同じ並びで返す`() {
        for (case in SkyGolden.RANKS) {
            assertEquals(case.expected.split(" "), SkyColorMath.rankDominantColors(rgbListOf(case.samples), 5), case.samples)
        }
    }

    @Test
    fun `主な色は最大の数で切る`() {
        val image = pixelsOf(25, 25) { x, y -> SkyRgb(x / 5 * 40, y / 5 * 40, 0) }
        assertEquals(5, SkyColorMath.dominantColors(image).size)
        assertEquals(2, SkyColorMath.dominantColors(image, maxCount = 2).size)
        assertFailsWith<IllegalArgumentException> { SkyColorMath.dominantColors(image, maxCount = 0) }
    }

    @Test
    fun `色温度はiOSの式と同じ`() {
        for ((color, kelvin) in SkyGolden.TEMPERATURES) {
            assertEquals(kelvin, SkyColorMath.correlatedColorTemperature(rgbOf(color)), color)
        }
        val steps = 0..255 step 17
        val all = steps.flatMap { r -> steps.flatMap { g -> steps.map { b -> SkyColorMath.correlatedColorTemperature(SkyRgb(r, g, b)) } } }
        assertEquals(SkyGolden.ALL_TEMPERATURES_CRC32, crc32Of(all.joinToString(",")), "17 刻みの全ての色のどこかが iOS と違う")
    }

    @Test
    fun `画像の色温度は全体の平均の色から求める`() {
        val half = pixelsOf(100, 100) { x, _ -> if (x < 50) black else white }
        assertEquals(6504, SkyColorMath.colorTemperature(half))
        assertEquals(5500, SkyColorMath.colorTemperature(pixelsOf(2, 2) { _, _ -> black }))
    }

    @Test
    fun `大きさと画素の数が合わない絵は作れない`() {
        assertFailsWith<IllegalArgumentException> { SkyPixels(IntArray(0), 0, 0) }
        assertFailsWith<IllegalArgumentException> { SkyPixels(IntArray(3), 2, 2) }
    }
}
