// ⭐️ 空の判定に渡す画素（Kiro android-sky-analysis タスク 2.1）
package com.yoshidometoru.soramoyou.contract.sky

/**
 * 正しい向きに直し、編集を全て掛けた後の小さな絵の画素。行 0 が上端。Android の型を使わない（JVM のテストだけで式を確かめるため）。
 *
 * @param argb 1 画素＝1 つの ARGB（ガンマ付きの sRGB）。長さは [width]×[height]。アルファは見ない（写真は不透明）
 */
class SkyPixels(val argb: IntArray, val width: Int, val height: Int) {
    init {
        require(width > 0 && height > 0) { "幅と高さは 1 以上: ${width}x$height" }
        require(argb.size == width * height) { "画素の数 ${argb.size} が ${width}x$height と合わない" }
    }
}

/** 0〜255 の色。区画の平均の色に使う。 */
internal data class SkyRgb(val r: Int, val g: Int, val b: Int) {
    /** `#RRGGBB`（大文字）。投稿の `skyColors` に書く形。 */
    val hex: String get() = "#" + channelHex(r) + channelHex(g) + channelHex(b)

    /** 各チャンネルを 8 刻みに切り捨てた色（近い色をまとめる）。 */
    fun quantized(): SkyRgb = SkyRgb(r / STEP * STEP, g / STEP * STEP, b / STEP * STEP)

    // String.format は端末の言語で数字の形が変わりうるので使わない
    private fun channelHex(v: Int): String = v.toString(16).uppercase().padStart(2, '0')

    private companion object {
        const val STEP = 8
    }
}
