// ⭐️ 平均の色・主な色・色温度の式（Kiro android-sky-analysis タスク 2.1・要件 2.1〜2.3）
package com.yoshidometoru.soramoyou.contract.sky

import com.yoshidometoru.soramoyou.contract.edit.SrgbTransfer
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 写真全体から主な色と色温度を求める。式は iOS の `ImageService`（`rankDominantColors`・`correlatedColorTemperature`）の写し。
 * iOS の空マスク（空の部分だけから色を取る処理）は写していない（利用者の決定 S2）。
 *
 * 平均は**線形の光の量**で取る。iOS の `CIAreaAverage` は線形の色空間で平均するので、白と黒が半分ずつなら 128 でなく 188 になる。
 */
object SkyColorMath {
    /** 主な色を選ぶときの、縦横の区画の数（iOS：5×5） */
    private const val COLOR_GRID = 5

    /** 求められないときの色温度（昼光。iOS と同じ） */
    private const val DEFAULT_KELVIN = 5500

    /** 0 とみなす幅（iOS と同じ） */
    private const val EPSILON = 1e-10

    /** 色温度の値域（K） */
    val KELVIN_RANGE: IntRange = 2000..10000

    /** 主な色（`#RRGGBB`・多い順）。1〜[maxCount] 色。 */
    fun dominantColors(pixels: SkyPixels, maxCount: Int = 5): List<String> {
        require(maxCount > 0) { "maxCount は 1 以上: $maxCount" }
        return rankDominantColors(cellAverages(pixels, pixels.height, COLOR_GRID), maxCount)
    }

    /** 全体の平均の色の色温度（K。[KELVIN_RANGE]）。 */
    fun colorTemperature(pixels: SkyPixels): Int =
        correlatedColorTemperature(average(pixels, 0, pixels.width, 0, pixels.height))

    /**
     * 上端から [bottom] 行目までを [grid]×[grid] に分けた、区画ごとの平均の色。
     *
     * 並びは「左の列から右へ、各列の中は下から上へ」（iOS の座標は下が原点なので、この順に観測する。主な色の代表は最初に観測した色）。
     * 小さい絵で幅か高さが 0 になる区画は数に入れない。
     */
    internal fun cellAverages(pixels: SkyPixels, bottom: Int, grid: Int): List<SkyRgb> = buildList {
        for (column in 0 until grid) {
            val x0 = column * pixels.width / grid
            val x1 = (column + 1) * pixels.width / grid
            for (row in grid - 1 downTo 0) {
                val y0 = row * bottom / grid
                val y1 = (row + 1) * bottom / grid
                if (x1 > x0 && y1 > y0) add(average(pixels, x0, x1, y0, y1))
            }
        }
    }

    /** 範囲（右端と下端は含まない）の平均の色。線形にして平均し、ガンマ付きに戻して四捨五入する。 */
    internal fun average(pixels: SkyPixels, x0: Int, x1: Int, y0: Int, y1: Int): SkyRgb {
        var r = 0.0
        var g = 0.0
        var b = 0.0
        for (y in y0 until y1) {
            for (x in x0 until x1) {
                val p = pixels.argb[y * pixels.width + x]
                r += SrgbTransfer.toLinearByte(p shr 16 and 0xFF)
                g += SrgbTransfer.toLinearByte(p shr 8 and 0xFF)
                b += SrgbTransfer.toLinearByte(p and 0xFF)
            }
        }
        val count = (x1 - x0).toDouble() * (y1 - y0)
        return SkyRgb(encodedByte(r / count), encodedByte(g / count), encodedByte(b / count))
    }

    private fun encodedByte(linear: Double): Int = (SrgbTransfer.toEncoded(linear) * 255).roundToInt().coerceIn(0, 255)

    /**
     * 近い色（8 刻みで同じ組）をまとめ、数の多い順に選ぶ。同数なら組の色の昇順。
     * 返すのは切り捨てた色でなく、その組で最初に観測した実際の色（iOS の `rankDominantColors` と同じ）。
     */
    internal fun rankDominantColors(samples: List<SkyRgb>, maxCount: Int): List<String> =
        samples.groupBy { it.quantized() }.entries
            .sortedWith(compareByDescending<Map.Entry<SkyRgb, List<SkyRgb>>> { it.value.size }.thenBy { it.key.hex })
            .take(maxCount)
            .map { it.value.first().hex }

    /** sRGB → 線形 → CIE XYZ（D65）→ 色度 xy → McCamy の近似式（iOS の `correlatedColorTemperature` と同じ係数）。 */
    internal fun correlatedColorTemperature(color: SkyRgb): Int {
        val r = SrgbTransfer.toLinearByte(color.r)
        val g = SrgbTransfer.toLinearByte(color.g)
        val b = SrgbTransfer.toLinearByte(color.b)
        val x = 0.4124 * r + 0.3576 * g + 0.1805 * b
        val y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        val z = 0.0193 * r + 0.1192 * g + 0.9505 * b

        val sum = x + y + z
        if (sum <= EPSILON) return DEFAULT_KELVIN // 真っ黒は色度が決まらない
        val divisor = 0.1858 - y / sum
        if (abs(divisor) <= EPSILON) return DEFAULT_KELVIN
        val n = (x / sum - 0.3320) / divisor
        val n2 = n * n
        val kelvin = (449.0 * (n2 * n)) + (3525.0 * n2) + (6823.3 * n) + 5520.33
        if (!kelvin.isFinite()) return DEFAULT_KELVIN
        return kelvin.toInt().coerceIn(KELVIN_RANGE) // toInt は切り捨て（iOS の Int() と同じ）
    }
}
