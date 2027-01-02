// ⭐️ 気分の額縁の色を iOS 版のソースと突き合わせ、ひとことが読める濃さかを確かめる単体テスト（気分フレーム）
package com.yoshidometoru.soramoyou.ui.theme

import androidx.compose.ui.graphics.Color
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.mood.MoodFrameLayout
import com.yoshidometoru.soramoyou.ui.SwiftTokenReader
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class MoodFrameColorsTest {

    @Test
    fun `気分の色は、iOSのMoodStyleが指す色と、数も値も同じ`() {
        val colors = SwiftTokenReader.ios("Utils/DesignTokens.swift").enumBody("Colors")
        // iOS の Mood.swift の case ごとの palette の名前を読み、その色を DesignTokens.swift から引く
        val swift = File("../../Soramoyou/Soramoyou/Models/Mood.swift").readText().substringAfter("static func style(for mood: Mood)")
        for (mood in Mood.entries) {
            val palette = swift.substringAfter("case .${mood.raw}:").substringAfter("palette: ").substringBefore("\n")
            val names = Regex("DesignTokens\\.Colors\\.(\\w+)").findAll(palette).map { it.groupValues[1] }.toList()
            val ios = if (palette.startsWith("[")) names.map { colors.color(it) } else colors.colors(names.single())
            val actual = MoodFrameColors.palette(mood)
            assertEquals(ios.size, actual.size, "$mood の色の数")
            ios.zip(actual).forEach { (expected, color) -> assertTrue(expected.matches(color), "$mood: iOS=$expected Android=$color") }
        }
    }

    @Test
    fun `ひとことの色は、iOSのおまかせと同じ白か濃い色`() {
        // iOS の resolveCaptionColor を動かした値（2027-01-02）：凛のクラシックだけが白、ほかのクラシックは白 12%
        val dark = Color(red = 0.12f, green = 0.12f, blue = 0.12f)
        for (mood in Mood.entries) {
            assertEquals(if (mood == Mood.DIGNIFIED) Color.White else dark, MoodFrameColors.caption(mood, FrameStyle.CLASSIC), "$mood")
            assertEquals(dark, MoodFrameColors.caption(mood, FrameStyle.MATTE), "$mood")
            assertEquals(Color.White, MoodFrameColors.caption(mood, FrameStyle.BOTTOM_BAND), "$mood")
        }
    }

    @Test
    fun `ひとことは、字を書く範囲のどこでも4_5以上の濃さの差がある`() {
        val checks = mutableListOf<ContrastMath.Check>()
        for ((w, h) in listOf(4000 to 3000, 3000 to 4000, 1000 to 1000, 1920 to 1080, 3000 to 1000, 300 to 200)) {
            for (mood in Mood.entries) for (style in FrameStyle.entries) {
                val layout = MoodFrameLayout.of(w, h, style, hasCaption = true, maxLongSide = 2048)
                val plate = checkNotNull(layout.plate)
                for (step in 0..10) {
                    // 帯の上下 16% を除いた、字を書く範囲
                    val inPlate = 0.16f + 0.68f * step / 10
                    val background = when (style) {
                        FrameStyle.CLASSIC -> {
                            val y = plate.top + plate.height * inPlate
                            gradient(MoodFrameColors.palette(mood).reversed(), y / layout.height)
                        }
                        FrameStyle.MATTE -> MoodFrameColors.matte
                        FrameStyle.BOTTOM_BAND -> bandAt(mood, inPlate)
                    }
                    checks += ContrastMath.Check("$w×$h $mood $style $step", MoodFrameColors.caption(mood, style), background, 4.5)
                }
            }
        }
        assertEquals(6 * 5 * 3 * 11, checks.size)
        assertEquals(emptyList(), ContrastMath.violations(checks))
    }

    /** 等間隔に並べた色のグラデーションの、上からの割合 [fraction] の色。 */
    private fun gradient(colors: List<Color>, fraction: Float): Color {
        val position = fraction * (colors.size - 1)
        val i = position.toInt().coerceAtMost(colors.size - 2)
        return ContrastMath.between(colors[i], colors[i + 1], position - i)
    }

    /** バンドの帯の、上からの割合 [fraction] の所の、下地に重ねた後の色。 */
    private fun bandAt(mood: Mood, fraction: Float): Color {
        val (top, bottom) = MoodFrameColors.band(mood)
        fun mix(a: Float, b: Float) = a + (b - a) * fraction
        val color = Color(mix(top.red, bottom.red), mix(top.green, bottom.green), mix(top.blue, bottom.blue), mix(top.alpha, bottom.alpha))
        return ContrastMath.over(color, MoodFrameColors.bandBase)
    }
}
