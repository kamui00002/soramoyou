// ⭐️ 空の種類と確度の式（Kiro android-sky-analysis タスク 2.2・要件 1.2〜1.6）
package com.yoshidometoru.soramoyou.contract.sky

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import kotlin.math.min
import kotlin.math.roundToInt

/** 判定した空の種類と確度（0〜1）。 */
data class SkyClassification(val type: SkyType, val confidence: Double) {
    /** 画面に出す百分率。iOS と同じく小数を切り捨てる。 */
    val confidencePercent: Int get() = (confidence * 100).toInt()
}

/** 色の分類（iOS の `ColorCategory`）。 */
internal enum class SkyColorCategory { BLUE, ORANGE, RED, YELLOW, PINK, PURPLE, GRAY, WHITE, BLACK, CYAN }

/** 色相（0〜360）・彩度（0〜1）・明度（0〜1）。 */
internal data class SkyHsv(val hue: Double, val saturation: Double, val brightness: Double)

/** 選んだ色と、区画の総数に対する割合。 */
internal data class SkyColorShare(val color: SkyRgb, val share: Double)

/**
 * 絵の上から 60% を空とみなして、空の種類を 1 つに決める。式は iOS の `SkyTypeClassifier` の写し。
 *
 * iOS で決まっていないのは「同数の色のどれを上位 5 色に入れるか」だけで、ここでは `#RRGGBB` の昇順に決める
 * （同じ画像と同じ時間帯から、毎回同じ答えを返すため：要件 1.6）。
 */
object SkyTypeRules {
    /** 種類を決めるときの、縦横の区画の数（iOS：4×4） */
    private const val TYPE_GRID = 4
    private const val MAX_COLORS = 5

    /** 空とみなす範囲（上端からの割合） */
    private const val SKY_FRACTION = 0.6

    /** @param timeOfDay 投稿に保存するものと同じ時間帯。撮影日時が無ければ null（時間帯の加算をしない） */
    fun classify(pixels: SkyPixels, timeOfDay: TimeOfDay?): SkyClassification {
        val bottom = (pixels.height * SKY_FRACTION).roundToInt().coerceAtLeast(1)
        val cells = SkyColorMath.cellAverages(pixels, bottom, TYPE_GRID)
        val mean = SkyColorMath.average(pixels, 0, pixels.width, 0, bottom)
        return decide(scores(topColors(cells), hsv(mean), timeOfDay))
    }

    /** 区画の色を 8 刻みに切り捨て、多い順に最大 5 色。同数は `#RRGGBB` の昇順。割合の分母は区画の総数。 */
    internal fun topColors(cells: List<SkyRgb>): List<SkyColorShare> =
        cells.groupingBy { it.quantized() }.eachCount().entries
            .sortedWith(compareByDescending<Map.Entry<SkyRgb, Int>> { it.value }.thenBy { it.key.hex })
            .take(MAX_COLORS)
            .map { SkyColorShare(it.key, it.value.toDouble() / cells.size) }

    internal fun hsv(color: SkyRgb): SkyHsv {
        val r = color.r / 255.0
        val g = color.g / 255.0
        val b = color.b / 255.0
        val max = maxOf(r, g, b)
        val delta = max - minOf(r, g, b)
        var hue = when {
            delta == 0.0 -> 0.0
            max == r -> 60 * (((g - b) / delta) % 6) // 符号を残す剰余（Swift の truncatingRemainder と同じ）。負は下で 360 を足す
            max == g -> 60 * (((b - r) / delta) + 2)
            else -> 60 * (((r - g) / delta) + 4)
        }
        if (hue < 0) hue += 360
        return SkyHsv(hue, if (max == 0.0) 0.0 else delta / max, max)
    }

    internal fun categorize(color: SkyRgb): SkyColorCategory {
        val (h, s, v) = hsv(color)
        if (s < 0.1) {
            return when {
                v > 0.9 -> SkyColorCategory.WHITE
                v < 0.2 -> SkyColorCategory.BLACK
                else -> SkyColorCategory.GRAY
            }
        }
        return when {
            h < 15 || h >= 345 -> SkyColorCategory.RED
            h < 45 -> SkyColorCategory.ORANGE
            h < 70 -> SkyColorCategory.YELLOW
            h < 200 -> SkyColorCategory.CYAN // iOS は 70〜165 と 165〜200 を分けて書くが、どちらもシアン
            h < 260 -> SkyColorCategory.BLUE
            h < 290 -> SkyColorCategory.PURPLE
            else -> SkyColorCategory.PINK
        }
    }

    /** 5 つの点数（[SkyType] の並び：晴れ・曇り・夕焼け・朝焼け・嵐）。どれも 1 を上限にする。 */
    internal fun scores(colors: List<SkyColorShare>, mean: SkyHsv, timeOfDay: TimeOfDay?): List<Double> {
        var blue = 0.0
        var warm = 0.0
        var pinkPurple = 0.0
        var gray = 0.0
        var white = 0.0
        var dark = 0.0
        for ((color, share) in colors) {
            when (categorize(color)) {
                SkyColorCategory.BLUE, SkyColorCategory.CYAN -> blue += share
                SkyColorCategory.ORANGE, SkyColorCategory.YELLOW, SkyColorCategory.RED -> warm += share
                SkyColorCategory.PINK, SkyColorCategory.PURPLE -> pinkPurple += share
                SkyColorCategory.GRAY -> gray += share
                SkyColorCategory.WHITE -> white += share
                SkyColorCategory.BLACK -> dark += share
            }
        }
        val (h, s, v) = mean

        // 足す順番も iOS と同じにする（小数の誤差まで揃え、百分率の切り捨てで 1 ずれないようにする）
        var clear = blue * 0.6
        if (s > 0.3) clear += 0.2
        if (v > 0.4 && v < 0.95) clear += 0.2
        if (h >= 180 && h <= 260) clear += 0.2

        var cloudy = (gray + white) * 0.5
        if (s < 0.2) cloudy += 0.3 else if (s < 0.35) cloudy += 0.15
        if (v > 0.3 && v < 0.85) cloudy += 0.2

        var sunset = warm * 0.5
        if (h <= 60 || h >= 300) sunset += 0.25
        if (s > 0.3) sunset += 0.15
        if (timeOfDay == TimeOfDay.EVENING) sunset += 0.2
        sunset += pinkPurple * 0.2

        var sunrise = warm * 0.3
        sunrise += pinkPurple * 0.3
        if (h <= 45 || h >= 280) sunrise += 0.2
        if (timeOfDay == TimeOfDay.MORNING) sunrise += 0.25
        if (v > 0.5) sunrise += 0.1

        var storm = dark * 0.4
        storm += gray * 0.3
        if (v < 0.35) storm += 0.3 else if (v < 0.5) storm += 0.15
        if (s < 0.3) storm += 0.15

        return listOf(clear, cloudy, sunset, sunrise, storm).map { min(1.0, it) }
    }

    /** 点数のいちばん高い種類。同点なら [SkyType] の並びで先のもの。確度は 1 位と 2 位の差が大きいほど高い。 */
    internal fun decide(scores: List<Double>): SkyClassification {
        val top = scores.max()
        val second = scores.sortedDescending()[1]
        return SkyClassification(SkyType.entries[scores.indexOf(top)], min(1.0, top * (1 + (top - second))))
    }
}
