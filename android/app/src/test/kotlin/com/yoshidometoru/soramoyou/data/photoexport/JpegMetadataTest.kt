// ⭐️ 保存・共有する JPEG から位置情報などを落とすことの単体テスト（android-photo-save-share 条件 12）
package com.yoshidometoru.soramoyou.data.photoexport

import java.awt.image.BufferedImage
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import javax.imageio.IIOImage
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class JpegMetadataTest {

    /** 本物の JPEG（JDK で書いたもの）。 */
    private val plain: ByteArray = jpegOf(progressive = false)

    private fun jpegOf(progressive: Boolean): ByteArray = ByteArrayOutputStream().also { out ->
        val image = BufferedImage(40, 30, BufferedImage.TYPE_INT_RGB)
        for (x in 0 until 40) for (y in 0 until 30) image.setRGB(x, y, (x * 6 shl 16) or (y * 8 shl 8) or (x * y % 256))
        val writer = ImageIO.getImageWritersByFormatName("jpg").next()
        val param = writer.defaultWriteParam
        if (progressive) param.progressiveMode = ImageWriteParam.MODE_DEFAULT
        ImageIO.createImageOutputStream(out).use { stream ->
            writer.output = stream
            writer.write(null, IIOImage(image, null, null), param)
        }
        writer.dispose()
    }.toByteArray()

    private fun segment(marker: Int, body: ByteArray): ByteArray {
        val length = body.size + 2
        return byteArrayOf(0xFF.toByte(), marker.toByte(), (length shr 8).toByte(), length.toByte()) + body
    }

    /** SOI の直後に [segments] を挟む。 */
    private fun withSegments(vararg segments: ByteArray): ByteArray =
        plain.copyOfRange(0, 2) + segments.fold(ByteArray(0)) { all, one -> all + one } + plain.copyOfRange(2, plain.size)

    /** 向きと、位置の目印の文字を入れた Exif。 */
    private fun exif(orientation: Int, little: Boolean): ByteArray {
        val tiff = if (little) {
            byteArrayOf(0x49, 0x49, 0x2A, 0, 8, 0, 0, 0, 1, 0, 0x12, 0x01, 3, 0, 1, 0, 0, 0, orientation.toByte(), 0, 0, 0, 0, 0, 0, 0)
        } else {
            byteArrayOf(0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation.toByte(), 0, 0, 0, 0, 0, 0)
        }
        return segment(0xE1, "Exif\u0000\u0000".toByteArray() + tiff + "GPS-IN-EXIF".toByteArray())
    }

    private fun ByteArray.has(text: String): Boolean = String(this, Charsets.ISO_8859_1).contains(text)

    private fun pixels(jpeg: ByteArray): List<Int> {
        val image = assertNotNull(ImageIO.read(ByteArrayInputStream(jpeg)))
        return image.getRGB(0, 0, image.width, image.height, null, 0, image.width).toList()
    }

    @Test
    fun `ExifとXMPとIPTCとコメントと、後ろの付け足しを落とし、絵は変えない`() {
        val dirty = withSegments(
            exif(orientation = 1, little = true),
            segment(0xE1, "http://ns.adobe.com/xap/1.0/\u0000GPS-IN-XMP".toByteArray()),
            segment(0xE2, "MPF\u0000GPS-IN-MPF".toByteArray()),
            segment(0xED, "Photoshop 3.0\u0000GPS-IN-IPTC".toByteArray()),
            segment(0xFE, "GPS-IN-COMMENT".toByteArray()),
        ) + withSegments(exif(orientation = 1, little = true))
        // 陽性対照：落とす前には入っている
        listOf("EXIF", "XMP", "MPF", "IPTC", "COMMENT").forEach { assertTrue(dirty.has("GPS-IN-$it"), it) }

        val clean = assertNotNull(jpegWithoutMetadata(dirty))

        assertFalse(clean.has("GPS-IN-"))
        assertFalse(clean.has("Exif"))
        assertEquals(pixels(plain), pixels(clean))
    }

    @Test
    fun `付け足しの無いJPEGは、そのまま返す`() {
        assertContentEquals(plain, jpegWithoutMetadata(plain))
    }

    @Test
    fun `知らない区画と、JFIFでないAPP0は落とす`() {
        val dirty = withSegments(
            segment(0xE0, "JFXX\u0000GPS-IN-JFXX".toByteArray()),
            segment(0xF0, "GPS-IN-JPG0".toByteArray()),
            segment(0x02, "GPS-IN-RESERVED".toByteArray()),
        )
        listOf("JFXX", "JPG0", "RESERVED").forEach { assertTrue(dirty.has("GPS-IN-$it"), it) }
        assertContentEquals(plain, jpegWithoutMetadata(dirty))
    }

    @Test
    fun `少しずつ鮮明になる形（絵の本体が何回も出る）のJPEGも、絵を変えずに通す`() {
        val progressive = jpegOf(progressive = true)
        // 前提：大きさの区画が SOF2 で、絵の始まり（SOS）が 2 回以上ある
        assertTrue(progressive.has("\u00FF\u00C2"))
        assertTrue(String(progressive, Charsets.ISO_8859_1).split("\u00FF\u00DA").size > 2)
        val dirty = progressive.copyOfRange(0, 2) + segment(0xFE, "GPS-IN-COMMENT".toByteArray()) + progressive.copyOfRange(2, progressive.size)
        assertContentEquals(progressive, jpegWithoutMetadata(dirty))
    }

    @Test
    fun `色の情報は残す`() {
        val icc = segment(0xE2, "ICC_PROFILE\u0000".toByteArray() + "COLOR".toByteArray())
        assertTrue(assertNotNull(jpegWithoutMetadata(withSegments(icc))).has("ICC_PROFILE\u0000COLOR"))
    }

    @Test
    fun `向きは残し、同じ区画の位置情報は落とす`() {
        for (little in listOf(true, false)) {
            for (orientation in 2..8) {
                val clean = assertNotNull(jpegWithoutMetadata(withSegments(exif(orientation, little))))
                assertFalse(clean.has("GPS-IN-"))
                // 付け直した Exif は、大きい桁が先の書き方。中身は、もう 1 回通しても変わらない
                val expected = exif(orientation, little = false)
                val rewritten = expected.copyOfRange(4, expected.size - "GPS-IN-EXIF".length)
                assertTrue(clean.has(String(rewritten, Charsets.ISO_8859_1)), "向き $orientation little=$little")
                assertContentEquals(clean, jpegWithoutMetadata(clean))
                assertEquals(pixels(plain), pixels(clean))
            }
        }
    }

    @Test
    fun `JPEGでないもの・途中で切れたものは、外へ出さない`() {
        assertNull(jpegWithoutMetadata(ByteArray(0)))
        assertNull(jpegWithoutMetadata("<html>".toByteArray()))
        assertNull(jpegWithoutMetadata(byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A)))
        // どこで切れても、例外でなく null になる
        for (size in 0 until plain.size - 1) assertNull(jpegWithoutMetadata(plain.copyOf(size)), "先頭 $size バイト")
    }
}
