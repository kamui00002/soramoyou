// ⭐️ 気分の額縁の色（iOS の Mood.swift・ImageCompositor.swift の写し。気分フレーム）
package com.yoshidometoru.soramoyou.ui.theme

import androidx.compose.ui.graphics.Color
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood

/**
 * 額縁と、額縁に書くひとことの色。写真に焼き込む色なので、端末のライト・ダークでは変えない。
 * 焼き込みとプレビューは、どちらもここから読む。
 */
object MoodFrameColors {

    /** 気分の色（iOS の `MoodStyle.palette`）。先頭が主色。 */
    fun palette(mood: Mood): List<Color> = when (mood) {
        Mood.CALM -> DesignTokens.Colors.daySkyGradient
        Mood.UPLIFTED -> listOf(DesignTokens.Colors.goldenHour, DesignTokens.Colors.sunsetOrange)
        Mood.WISTFUL -> DesignTokens.Colors.eveningSkyGradient
        Mood.DIGNIFIED -> DesignTokens.Colors.nightSkyGradient
        Mood.DREAMY -> listOf(DesignTokens.Colors.pastelPurple, DesignTokens.Colors.softPink)
    }

    /** ひとことの色（iOS の「おまかせ」＝`resolveCaptionColor`）。クラシックは主色の明るさで、白か濃い色を選ぶ。 */
    fun caption(mood: Mood, style: FrameStyle): Color = when (style) {
        FrameStyle.CLASSIC -> {
            val primary = palette(mood).first()
            val brightness = 0.2126f * primary.red + 0.7152f * primary.green + 0.0722f * primary.blue
            if (brightness > 0.6f) DARK_TEXT else Color.White
        }
        FrameStyle.MATTE -> DARK_TEXT
        FrameStyle.BOTTOM_BAND -> Color.White
    }

    /** ひとことの薄い影（iOS と同じ黒 25%）。 */
    val captionShadow: Color = Color.Black.copy(alpha = 0.25f)

    /** 写真を囲む線（クラシック＝白、マット＝主色）と、バンドの上辺の線（主色）。 */
    fun line(mood: Mood, style: FrameStyle): Color = when (style) {
        FrameStyle.CLASSIC -> Color.White.copy(alpha = 0.9f)
        FrameStyle.MATTE -> palette(mood).first().copy(alpha = 0.95f)
        FrameStyle.BOTTOM_BAND -> palette(mood).first()
    }

    /** マットの余白の色。 */
    val matte: Color = Color(red = 0.98f, green = 0.98f, blue = 0.98f)

    /** バンドの下地。帯の色は上が透明なので、JPEG にする前に不透明の色を敷く。 */
    val bandBase: Color = Color.Black

    /** バンドの帯の色。上（透明の主色）→ 下（主色に黒を 55% 混ぜた、不透明度 90% の色）。 */
    fun band(mood: Mood): List<Color> {
        val primary = palette(mood).first()
        val deep = Color(red = primary.red * 0.45f, green = primary.green * 0.45f, blue = primary.blue * 0.45f, alpha = 0.9f)
        return listOf(primary.copy(alpha = 0f), deep)
    }

    /** 明るい所に書く濃い文字（白 12%）。 */
    private val DARK_TEXT: Color = Color(red = 0.12f, green = 0.12f, blue = 0.12f)
}
