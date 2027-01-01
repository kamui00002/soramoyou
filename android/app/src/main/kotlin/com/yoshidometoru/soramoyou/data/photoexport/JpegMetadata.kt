// ⭐️ 保存・共有する JPEG から、位置情報などの付け足しの情報を落とす（android-photo-save-share 条件 12）
package com.yoshidometoru.soramoyou.data.photoexport

import java.io.ByteArrayOutputStream

/**
 * [jpeg] から、撮影の情報（Exif・XMP・IPTC・コメント・メーカー独自の区画）と、画像の終わりより後ろの付け足しを落とした写しを返す。
 * JPEG として最後まで読めないものは null（位置情報が残っていないと言い切れないので、呼ぶ側は保存も共有もしない）。
 *
 * - 位置情報は Exif だけでなく XMP や、後ろに付いた 2 枚目の画像にも入りうる。消すものを数え上げず、**残すものを決める**
 * - 残すのは、絵を描くのに要る区画と、色の情報（ICC）だけ。画素は作り直さないので、画質は変わらない
 * - 向きの情報（Exif の Orientation）が「そのまま」以外なら、向きだけを入れた小さな Exif を付け直す（落とすと写真が横倒しになる）
 *
 * iOS 版は UIImage にしてから保存・共有するので、同じく撮影の情報は残らない。
 */
internal fun jpegWithoutMetadata(jpeg: ByteArray): ByteArray? {
    if (jpeg.size < 4 || jpeg.u8(0) != MARKER || jpeg.u8(1) != SOI) return null
    val body = ByteArrayOutputStream(jpeg.size)
    val jfif = ByteArrayOutputStream()
    var orientation: Int? = null
    var position = 2
    while (position + 1 < jpeg.size) {
        if (jpeg.u8(position) != MARKER) return null
        val marker = jpeg.u8(position + 1)
        when {
            // 印の前に 0xFF が余分に並んでいてもよい決まり
            marker == MARKER -> position++
            marker == EOI -> {
                // ここで終える。後ろに付いた別の画像などは写さない
                return ByteArrayOutputStream(jpeg.size).apply {
                    write(MARKER)
                    write(SOI)
                    write(jfif.toByteArray())
                    orientation?.let { write(orientationOnlyExif(it)) }
                    write(body.toByteArray())
                    write(MARKER)
                    write(EOI)
                }.toByteArray()
            }
            marker == TEM || marker in RST0..RST7 -> {
                body.write(jpeg, position, 2)
                position += 2
            }
            else -> {
                if (position + 3 >= jpeg.size) return null
                // 長さは、長さの欄の 2 バイトを含む
                val length = jpeg.u16(position + 2)
                val end = position + 2 + length
                if (length < 2 || end > jpeg.size) return null
                if (marker == APP1 && orientation == null) orientation = exifOrientation(jpeg, position + 4, end)
                when {
                    // APP0 は、絵の大きさの単位などの決まった情報（JFIF）だけ。ほかの中身（小さな見本の絵など）は写さない
                    marker == APP0 -> if (jpeg.startsWith(JFIF_HEADER, position + 4, end)) jfif.write(jpeg, position, end - position)
                    isNeededToDraw(jpeg, marker, position + 4, end) -> body.write(jpeg, position, end - position)
                }
                position = end
                if (marker == SOS) {
                    // 絵の本体。0xFF の次が 0x00 か RST でない所まで、まとめて写す
                    val next = endOfScan(jpeg, position) ?: return null
                    body.write(jpeg, position, next - position)
                    position = next
                }
            }
        }
    }
    // 終わりの印が無い＝途中で切れている
    return null
}

/** 絵を描くのに要る区画か。絵の描き方の区画と、APPn のうち色の情報（ICC）・色の変換の仕方（Adobe）だけを残す。知らない区画は落とす。 */
private fun isNeededToDraw(jpeg: ByteArray, marker: Int, from: Int, end: Int): Boolean = when (marker) {
    APP2 -> jpeg.startsWith(ICC_HEADER, from, end)
    APP14 -> jpeg.startsWith(ADOBE_HEADER, from, end)
    in FRAME_FIRST..FRAME_LAST -> true
    else -> false
}

/** [from] から始まる絵の本体の終わり（次の区画の印の位置）。見つからなければ null。 */
private fun endOfScan(jpeg: ByteArray, from: Int): Int? {
    var i = from
    while (i + 1 < jpeg.size) {
        if (jpeg.u8(i) == MARKER) {
            val next = jpeg.u8(i + 1)
            if (next != 0 && next != MARKER && next !in RST0..RST7) return i
        }
        i++
    }
    return null
}

/** Exif の区画から、向き（2〜8）を読む。Exif でない・向きが無い・「そのまま」（1）・読めない、は null。 */
private fun exifOrientation(jpeg: ByteArray, from: Int, end: Int): Int? {
    if (!jpeg.startsWith(EXIF_HEADER, from, end)) return null
    val tiff = from + EXIF_HEADER.size
    if (tiff + 8 > end) return null
    val little = when (jpeg.u16(tiff)) {
        0x4949 -> true
        0x4D4D -> false
        else -> return null
    }
    fun short(at: Int): Int = if (little) jpeg.u8(at) or (jpeg.u8(at + 1) shl 8) else jpeg.u16(at)
    fun long(at: Int): Long =
        if (little) short(at).toLong() or (short(at + 2).toLong() shl 16) else (short(at).toLong() shl 16) or short(at + 2).toLong()

    val directory = tiff + long(tiff + 4)
    if (directory + 2 > end) return null
    val entries = short(directory.toInt())
    for (n in 0 until entries) {
        val entry = directory.toInt() + 2 + n * IFD_ENTRY_SIZE
        if (entry + IFD_ENTRY_SIZE > end) return null
        if (short(entry) == ORIENTATION_TAG) return short(entry + 8).takeIf { it in 2..8 }
    }
    return null
}

/** 向きだけを入れた Exif の区画（印と長さを含む）。 */
private fun orientationOnlyExif(orientation: Int): ByteArray = byteArrayOf(
    0xFF.toByte(), APP1.toByte(), 0x00, 0x22, // 印・長さ（34 バイト）
    *EXIF_HEADER,
    0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // 大きい桁が先・最初の表は 8 バイト目から
    0x00, 0x01, // 項目は 1 つ
    0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, orientation.toByte(), 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, // 次の表は無い
)

private fun ByteArray.u8(at: Int): Int = this[at].toInt() and 0xFF

private fun ByteArray.u16(at: Int): Int = (u8(at) shl 8) or u8(at + 1)

private fun ByteArray.startsWith(header: ByteArray, from: Int, end: Int): Boolean =
    from + header.size <= end && header.indices.all { this[from + it] == header[it] }

private val EXIF_HEADER = "Exif\u0000\u0000".toByteArray(Charsets.US_ASCII)
private val JFIF_HEADER = "JFIF\u0000".toByteArray(Charsets.US_ASCII)
private val ICC_HEADER = "ICC_PROFILE\u0000".toByteArray(Charsets.US_ASCII)
private val ADOBE_HEADER = "Adobe".toByteArray(Charsets.US_ASCII)

private const val MARKER = 0xFF
private const val TEM = 0x01

/** 絵の描き方の区画の範囲（大きさ SOF・表 DHT と DQT・絵の始まり SOS・再開の間隔 DRI など）。 */
private const val FRAME_FIRST = 0xC0
private const val FRAME_LAST = 0xDF

private const val RST0 = 0xD0
private const val RST7 = 0xD7
private const val SOI = 0xD8
private const val EOI = 0xD9
private const val SOS = 0xDA
private const val APP0 = 0xE0
private const val APP1 = 0xE1
private const val APP2 = 0xE2
private const val APP14 = 0xEE
private const val ORIENTATION_TAG = 0x0112
private const val IFD_ENTRY_SIZE = 12
