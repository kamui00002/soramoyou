// ⭐️ 空の自動判定が、端末の本物の画像 API を通しても iOS 版の値と合うことを確かめる（Kiro android-sky-analysis タスク 9.1・要件 1.3・1.7・8.3〜8.5）
package com.yoshidometoru.soramoyou.data.image

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.edit.EditGeometry
import com.yoshidometoru.soramoyou.contract.edit.NormalizedRect
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import com.yoshidometoru.soramoyou.platform.ScreenName
import java.io.File
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 期待値は iOS 版の手順で計算した [SkyImageGolden]。許容差は設計書で実装の前に決めたもので、**通すために広げない**（広げるときは利用者の承認が要る）。
 * Firebase のエミュレータは使わない。
 *
 * 区画の平均は、本体の式を使わずにこのテストの中で計算し直す（読み込んだ絵そのものが合っているかを、式と分けて見るため）。
 *
 * 手元だけの写真は、アプリの外部フォルダの `sky-photos/` に写真と `photo-golden.txt` を置いたときだけ比べる。無ければ「飛ばした」になる（通ったことにしない）。
 */
@RunWith(AndroidJUnit4::class)
class SkyAnalyzerDeviceTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val analytics = RecordingAnalytics()
    private val renderer = DefaultEditPreviewRenderer(AndroidImageCodec(context.contentResolver), analytics)
    private val analyzer = DefaultSkyAnalyzer(renderer, analytics)
    private val dir = File(context.cacheDir, "sky-analyzer-device-test").apply { mkdirs() }

    @After
    fun deletePhotos() {
        dir.deleteRecursively()
    }

    @Test
    fun 模様の画像の平均の色と色温度と種類がiOS版の値と合う() = runBlocking<Unit> {
        val problems = SkyImageGolden.PATTERNS.flatMap { p ->
            differences(p.name, savePng(p.name, draw(p)), PhotoEdit(), goldenOf(p))
        }
        assertEquals("ずれ: $problems", emptyList<String>(), problems)
        assertTrue("失敗の記録: ${analytics.errors}", analytics.errors.isEmpty())
    }

    @Test
    fun EXIFの向きと利用者の回転を直した絵で判定する() = runBlocking<Unit> {
        val problems = SkyImageGolden.PATTERNS.flatMap { p ->
            val upright = draw(p)
            // 反時計回りに 90 度寝かせて保存し、EXIF の 6（時計回りに 90 度回して見る）を付ける → 正しい向きに戻る
            val exif = saveJpeg("${p.name}-exif", rotated(upright, 270f), ExifInterface.ORIENTATION_ROTATE_90)
            // 上下逆さまに保存し、利用者が 2 回（180 度）回す → 正しい向きに戻る
            val turned = savePng("${p.name}-turned", rotated(upright, 180f))
            differences("${p.name}（EXIF 6）", exif, PhotoEdit(), goldenOf(p)) +
                differences("${p.name}（回転 2）", turned, PhotoEdit(geometry = EditGeometry(quarterTurns = 2)), goldenOf(p))
        }
        assertEquals("ずれ: $problems", emptyList<String>(), problems)
    }

    @Test
    fun 切り抜いた範囲だけで判定する() = runBlocking<Unit> {
        // 模様の左と上に、模様と同じ大きさの余白（赤紫）を足した絵から、模様の所だけを切り抜く
        val crop = NormalizedRect(0.5, 0.5, 1.0, 1.0)
        val problems = SkyImageGolden.PATTERNS.flatMap { p ->
            val pattern = draw(p)
            val padded = Bitmap.createBitmap(pattern.width * 2, pattern.height * 2, Bitmap.Config.ARGB_8888)
            padded.eraseColor(Color.MAGENTA)
            Canvas(padded).drawBitmap(pattern, pattern.width.toFloat(), pattern.height.toFloat(), null)
            differences(p.name, savePng("${p.name}-crop", padded), PhotoEdit(geometry = EditGeometry(0, crop)), goldenOf(p))
        }
        assertEquals("ずれ: $problems", emptyList<String>(), problems)
    }

    /** 比べる道具の陽性対照：わざと違う模様の値と比べると、平均の色・色温度・種類のどれも「ずれ」になる。 */
    @Test
    fun 違う画像の値と比べるとずれが見つかる() = runBlocking<Unit> {
        val sunset = SkyImageGolden.PATTERNS.single { it.name == "sunset" }
        val clear = SkyImageGolden.PATTERNS.single { it.name == "clear" }
        val problems = differences("対照", savePng("control", draw(sunset)), PhotoEdit(), goldenOf(clear))
        for (what in listOf("区画", "全体の平均", "色温度", "種類")) assertTrue("$what のずれが見つからない: $problems", problems.any { what in it })
    }

    @Test
    fun 手元の写真がiOS版の値と合う() = runBlocking<Unit> {
        val photos = File(context.getExternalFilesDir(null), "sky-photos")
        val list = File(photos, "photo-golden.txt")
        assumeTrue("手元の写真が置かれていないので飛ばす", list.canRead())
        val rows = list.readLines().filter { it.isNotBlank() && !it.startsWith("#") }.map { it.split("|") }
        assertEquals("写真の数", 9, rows.size)
        val problems = rows.flatMap { (name, cells, mean, kelvin, types) ->
            // 細かい模様の写真 09 だけは 12 以内（設計書の許容差）
            val tolerance = if (name == "09.jpg") 12 else COLOR_TOLERANCE
            val golden = Golden(cells.split(" ").map(::colorOf), colorOf(mean), kelvin.toInt(), types.split(" "), tolerance)
            differences(name, Uri.fromFile(File(photos, name)).toString(), PhotoEdit(), golden)
        }
        assertEquals("ずれ: $problems", emptyList<String>(), problems)
    }

    // ── 比べる ──

    private class Golden(val cells: List<IntArray>, val mean: IntArray, val kelvin: Int, val types: List<String>, val tolerance: Int = COLOR_TOLERANCE)

    private fun goldenOf(p: SkyImageGolden.Pattern) = Golden(p.cells.split(" ").map(::colorOf), colorOf(p.mean), p.kelvin, p.types.split(" "))

    /** 期待値とのずれの説明の一覧（合っていれば空）。測った差と時間は Logcat（タグ [TAG]）にも出す。 */
    private suspend fun differences(label: String, uri: String, edit: PhotoEdit, golden: Golden): List<String> {
        val photo = PickedPhoto(uri, 0)
        val base = when (val loaded = renderer.loadEdited(photo, edit, DefaultSkyAnalyzer.ANALYSIS_LONG_EDGE)) {
            is AppResult.Ok -> loaded.value
            is AppResult.Err -> return listOf("$label：読めない ${loaded.error}")
        }
        val problems = mutableListOf<String>()
        val cells = (0 until GRID).flatMap { col ->
            (GRID - 1 downTo 0).map { row ->
                linearMean(base, col * base.width / GRID, (col + 1) * base.width / GRID, row * base.height / GRID, (row + 1) * base.height / GRID)
            }
        }
        assertEquals("期待値の区画の数", GRID * GRID, golden.cells.size)
        val cellGap = cells.zip(golden.cells).maxOf { (a, b) -> gap(a, b) }
        val meanGap = gap(linearMean(base, 0, base.width, 0, base.height), golden.mean)
        if (cellGap > golden.tolerance) problems += "$label：区画の色の差 $cellGap"
        if (meanGap > golden.tolerance) problems += "$label：全体の平均の色の差 $meanGap"

        val started = SystemClock.elapsedRealtime()
        val results = TIMES.map { analyzer.analyze(photo, edit, it) }
        val millis = (SystemClock.elapsedRealtime() - started) / TIMES.size
        val kelvin = results.first().colorTemperature
        if (kelvin == null || abs(kelvin - golden.kelvin) > golden.kelvin * KELVIN_TOLERANCE) problems += "$label：色温度 $kelvin（iOS ${golden.kelvin}）"
        assertEquals("期待値の時間帯の数", TIMES.size, golden.types.size)
        results.zip(golden.types).forEachIndexed { i, (result, type) ->
            // `-` は、iOS の答えが起動ごとに揺れるもの（比べない）
            if (type != "-" && result.classification?.type?.raw != type) {
                problems += "$label：時間帯 ${TIMES[i]} の種類 ${result.classification?.type?.raw}（iOS $type）"
            }
        }
        Log.i(TAG, "$label ${base.width}x${base.height} 区画の差=$cellGap 平均の差=$meanGap 色温度=$kelvin/${golden.kelvin} 判定 1 回=${millis}ms")
        return problems
    }

    /** 線形の光の量の平均（sRGB の定義の式から書き直したもの。本体の関数は使わない）。 */
    private fun linearMean(base: PreviewBase, x0: Int, x1: Int, y0: Int, y1: Int): IntArray {
        val sum = DoubleArray(3)
        for (y in y0 until y1) for (x in x0 until x1) {
            val p = base.pixels[y * base.width + x]
            for (k in 0..2) sum[k] += TO_LINEAR[p shr (16 - 8 * k) and 0xFF]
        }
        val count = (x1 - x0) * (y1 - y0)
        return IntArray(3) { k ->
            val v = sum[k] / count
            ((if (v <= 0.0031308) v * 12.92 else 1.055 * v.pow(1 / 2.4) - 0.055) * 255).roundToInt()
        }
    }

    private fun gap(a: IntArray, b: IntArray): Int = (0..2).maxOf { abs(a[it] - b[it]) }

    private fun colorOf(hex: String): IntArray = channels(hex.removePrefix("#").toInt(16))

    private fun channels(rgb: Int) = intArrayOf(rgb shr 16 and 0xFF, rgb shr 8 and 0xFF, rgb and 0xFF)

    // ── 絵を作る ──

    /** [SkyImageGolden] の説明のとおりに模様を描く。 */
    private fun draw(p: SkyImageGolden.Pattern): Bitmap {
        val width = SkyImageGolden.WIDTH
        val height = SkyImageGolden.HEIGHT
        val pixels = IntArray(width * height)
        if (p.bands.isEmpty()) {
            for (i in pixels.indices) pixels[i] = if (i % width < width / 2) Color.BLACK else Color.WHITE
        } else {
            var top = 0
            for (band in p.bands) {
                val n = band.bottom - top - 1
                val from = channels(band.from)
                val to = channels(band.to)
                for (y in top until band.bottom) {
                    val i = y - top
                    val (r, g, b) = IntArray(3) { (from[it] * (n - i) + to[it] * i) / n }
                    pixels.fill(Color.rgb(r, g, b), y * width, (y + 1) * width)
                }
                top = band.bottom
            }
            assertEquals("${p.name} の帯が下端まである", height, top)
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }

    private fun rotated(source: Bitmap, degrees: Float): Bitmap =
        Bitmap.createBitmap(source, 0, 0, source.width, source.height, Matrix().apply { postRotate(degrees) }, false)

    private fun savePng(name: String, bitmap: Bitmap): String {
        val file = File(dir, "$name.png")
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return Uri.fromFile(file).toString()
    }

    private fun saveJpeg(name: String, bitmap: Bitmap, orientation: Int): String {
        val file = File(dir, "$name.jpg")
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 100, it) }
        ExifInterface(file).apply {
            setAttribute(ExifInterface.TAG_ORIENTATION, orientation.toString())
            saveAttributes()
        }
        assertEquals("向きが書けている", orientation, ExifInterface(file).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0))
        return Uri.fromFile(file).toString()
    }

    /** 失敗の記録を控える偽物（`src/test` の偽物は端末のテストから見えないので、ここに置く）。 */
    private class RecordingAnalytics : AnalyticsFacade {
        val errors = mutableListOf<Pair<AppError, String>>()
        override fun logEvent(name: EventName, params: Map<String, ParamValue>) = Unit
        override fun logScreen(name: ScreenName) = Unit
        override fun logError(error: AppError, context: String) {
            errors += error to context
        }
        override fun setUserId(uid: Uid?) = Unit
    }

    private companion object {
        const val TAG = "SkyAnalyzerDeviceTest"
        const val GRID = 5

        /** 許容差（設計書「許容差」。写真 09 だけは 12） */
        const val COLOR_TOLERANCE = 6
        const val KELVIN_TOLERANCE = 0.03

        /** [SkyImageGolden.Pattern.types] の並び */
        val TIMES = listOf(null, TimeOfDay.MORNING, TimeOfDay.AFTERNOON, TimeOfDay.EVENING, TimeOfDay.NIGHT)
        val TO_LINEAR = DoubleArray(256) { val v = it / 255.0; if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4) }
    }
}
