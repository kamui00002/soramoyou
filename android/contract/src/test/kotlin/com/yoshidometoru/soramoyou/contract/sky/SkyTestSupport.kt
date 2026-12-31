// ⭐️ 空の判定のテストの道具（Kiro android-sky-analysis タスク 2）
package com.yoshidometoru.soramoyou.contract.sky

import java.util.zip.CRC32

/** `#RRGGBB` → 色 */
internal fun rgbOf(hex: String): SkyRgb {
    val v = hex.removePrefix("#").toInt(16)
    return SkyRgb(v shr 16 and 0xFF, v shr 8 and 0xFF, v and 0xFF)
}

/** 空白で区切った `#RRGGBB` の並び → 色の一覧 */
internal fun rgbListOf(text: String): List<SkyRgb> = text.split(" ").map(::rgbOf)

internal fun crc32Of(text: String): Long = CRC32().apply { update(text.toByteArray(Charsets.US_ASCII)) }.value

/** 位置（x, y。y=0 が上端）から色を決めた絵 */
internal fun pixelsOf(width: Int, height: Int, color: (Int, Int) -> SkyRgb): SkyPixels =
    SkyPixels(
        IntArray(width * height) { i ->
            val (r, g, b) = color(i % width, i / width)
            (0xFF shl 24) or (r shl 16) or (g shl 8) or b
        },
        width,
        height,
    )
