// ⭐️ 空の種類と確度の単体テスト（Kiro android-sky-analysis タスク 2.2・要件 1.2〜1.6・8.1・8.5）
package com.yoshidometoru.soramoyou.contract.sky

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

/**
 * 期待値は iOS の Swift の式を動かして得た値（[SkyGolden]）。小数の差は 1e-9 以内（要件 8.1）。
 *
 * 陽性対照（壊す場所は SkyTypeRules.kt）：
 * - 点数の係数を 1 つ変える → 「点数・確度・種類はiOSの式と同じ」が赤
 * - 上 60% でなく全体を見る → 「上から60パーセントだけを見る」が赤
 * - 同数の並びを決めない → 「同数の色は昇順で選ぶ」が赤
 */
class SkyTypeRulesTest {
    private val sky = SkyRgb(80, 144, 240)
    // 暗い地面だと、範囲を間違えても「晴れ・確度 1.0」に張り付いて違いが見えない。青と別の種類になる色にする
    private val ground = SkyRgb(240, 128, 48)

    private fun assertResult(
        what: String, scores: List<Double>,
        expectedScores: List<Double>, confidence: Double, percent: Int, type: SkyType?,
    ) {
        SkyType.entries.forEachIndexed { i, t -> assertEquals(expectedScores[i], scores[i], 1e-9, "$what の ${t.raw} の点数") }
        val result = SkyTypeRules.decide(scores)
        assertEquals(confidence, result.confidence, 1e-9, "$what の確度")
        assertEquals(percent, result.confidencePercent, "$what の百分率")
        if (type != null) assertEquals(type, result.type, "$what の種類")
    }

    @Test
    fun `色の分類はiOSの式と同じ`() {
        for ((color, name) in SkyGolden.CATEGORIES) {
            assertEquals(name, SkyTypeRules.categorize(rgbOf(color)).name.lowercase(), color)
        }
        // 判定に来るのは 8 刻みの色だけなので、その全部（32768 色）を 1 つの値にまとめて比べる
        val all = StringBuilder()
        for (r in 0 until 256 step 8) for (g in 0 until 256 step 8) for (b in 0 until 256 step 8) {
            all.append(SkyGolden.CATEGORY_LETTERS.getValue(SkyTypeRules.categorize(SkyRgb(r, g, b)).name.lowercase()))
        }
        assertEquals(32768, all.length)
        assertEquals(SkyGolden.ALL_CATEGORIES_CRC32, crc32Of(all.toString()), "8 刻みの全ての色のどこかが iOS と違う")
    }

    @Test
    fun `色相・彩度・明度はiOSの式と同じ`() {
        for (case in SkyGolden.HSV) {
            val actual = SkyTypeRules.hsv(rgbOf(case.rgb))
            assertEquals(case.hue, actual.hue, 1e-9, "${case.rgb} の色相")
            assertEquals(case.saturation, actual.saturation, 1e-9, "${case.rgb} の彩度")
            assertEquals(case.brightness, actual.brightness, 1e-9, "${case.rgb} の明度")
        }
    }

    @Test
    fun `点数・確度・種類はiOSの式と同じ（選んだ色を渡す形）`() {
        for (case in SkyGolden.SCORES) {
            val colors = case.colors.split(" ").map { SkyColorShare(rgbOf(it.substringBefore(":")), it.substringAfter(":").toInt() / 16.0) }
            val scores = SkyTypeRules.scores(colors, SkyTypeRules.hsv(rgbOf(case.mean)), case.time)
            assertResult("${case.colors} ${case.mean} ${case.time}", scores, case.scores, case.confidence, case.percent, case.type)
        }
    }

    @Test
    fun `点数・確度・種類はiOSの式と同じ（区画から通し）`() {
        for (case in SkyGolden.CELLS) {
            val colors = SkyTypeRules.topColors(rgbListOf(case.cells))
            val scores = SkyTypeRules.scores(colors, SkyTypeRules.hsv(rgbOf(case.mean)), case.time)
            assertResult("${case.cells} ${case.mean} ${case.time}", scores, case.scores, case.confidence, case.percent, case.type)
        }
        assertEquals(SkyType.entries.toSet(), SkyGolden.CELLS.mapNotNull { it.type }.toSet(), "5 つの種類が黄金値にそろっている")
    }

    @Test
    fun `同数の色は昇順で選ぶ`() {
        // 16 色が 1 区画ずつ。どの順に観測しても、#RRGGBB の小さい 5 色になる
        val cells = (0 until 16).map { SkyRgb(it * 16, 0, 0) }
        val expected = cells.take(5).map { SkyColorShare(it, 1 / 16.0) }
        assertEquals(expected, SkyTypeRules.topColors(cells))
        assertEquals(expected, SkyTypeRules.topColors(cells.reversed()))
    }

    @Test
    fun `点数が同じなら、晴れ・曇り・夕焼け・朝焼け・嵐の順で先のもの`() {
        SkyType.entries.forEachIndexed { i, type ->
            val scores = List(5) { if (it >= i) 0.5 else 0.1 }
            assertEquals(type, SkyTypeRules.decide(scores).type)
        }
    }

    @Test
    fun `上から60パーセントだけを見る`() {
        // 100 行のうち 60 行目までが空、その下が橙の地面
        val upright = pixelsOf(40, 100) { _, y -> if (y < 60) sky else ground }
        val onlySky = pixelsOf(40, 100) { _, _ -> sky }
        assertEquals(SkyTypeRules.classify(onlySky, null), SkyTypeRules.classify(upright, null))
        assertEquals(SkyType.CLEAR, SkyTypeRules.classify(upright, null).type)
        // 上下を逆にすると、見る範囲に地面が入って答えが変わる
        val flipped = pixelsOf(40, 100) { _, y -> if (y >= 40) sky else ground }
        assertNotEquals(SkyTypeRules.classify(upright, null), SkyTypeRules.classify(flipped, null))
    }

    @Test
    fun `同じ画像と時間帯なら何度でも同じ答え`() {
        val image = pixelsOf(64, 48) { x, y -> SkyRgb(x * 4, y * 5, (x * y) % 256) }
        for (time in listOf(null) + TimeOfDay.entries) {
            assertEquals(1, List(20) { SkyTypeRules.classify(image, time) }.toSet().size, "$time")
        }
    }

    @Test
    fun `時間帯は夕方が夕焼け、朝が朝焼けの点数だけを上げる`() {
        val colors = listOf(SkyColorShare(SkyRgb(240, 128, 48), 1.0))
        val mean = SkyTypeRules.hsv(SkyRgb(240, 128, 48))
        val none = SkyTypeRules.scores(colors, mean, null)
        for (time in TimeOfDay.entries) {
            val changed = SkyTypeRules.scores(colors, mean, time).zip(none).mapIndexedNotNull { i, (a, b) -> SkyType.entries[i].takeIf { a > b } }
            val expected = when (time) {
                TimeOfDay.EVENING -> listOf(SkyType.SUNSET)
                TimeOfDay.MORNING -> listOf(SkyType.SUNRISE)
                TimeOfDay.AFTERNOON, TimeOfDay.NIGHT -> emptyList()
            }
            assertEquals(expected, changed, "$time")
        }
    }

    @Test
    fun `1画素の画像でも判定できる`() {
        assertEquals(SkyType.CLEAR, SkyTypeRules.classify(pixelsOf(1, 1) { _, _ -> sky }, null).type)
    }
}
