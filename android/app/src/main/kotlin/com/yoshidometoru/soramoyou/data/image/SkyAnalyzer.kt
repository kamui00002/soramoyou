// ⭐️ 投稿の 1 枚目から、空の種類・主な色・色温度を自動で求める部品（Kiro android-sky-analysis タスク 4・要件 1.1・1.8・5.1〜5.3）
package com.yoshidometoru.soramoyou.data.image

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.contract.sky.SkyClassification
import com.yoshidometoru.soramoyou.contract.sky.SkyColorMath
import com.yoshidometoru.soramoyou.contract.sky.SkyPixels
import com.yoshidometoru.soramoyou.contract.sky.SkyTypeRules
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 正しい向きに直し、編集（回転・切り抜き・フィルター・ツール）を全て掛けた、小さな絵の画素を返す窓口。 */
fun interface EditedPixelsLoader {
    /** 長辺は [longEdge] 以下（拡大しない）。読めなければ `ImageUnreadable`（記録は呼ぶ側）。 */
    suspend fun loadEdited(photo: PickedPhoto, edit: PhotoEdit, longEdge: Int): AppResult<PreviewBase>
}

/** 自動判定の結果。求められなかった項目だけが null になる（要件 5.2）。 */
data class SkyAnalysis(
    val classification: SkyClassification?,
    val colors: List<String>?,
    val colorTemperature: Int?,
) {
    companion object {
        /** どれも求められなかった。 */
        val NONE = SkyAnalysis(classification = null, colors = null, colorTemperature = null)
    }
}

/** 自動判定の進み具合。投稿の画面が持ち、投稿の処理が待つ。 */
sealed interface SkyAnalysisState {
    /** 判定していない（始めていない・取りやめた）。 */
    data object Idle : SkyAnalysisState
    data object Running : SkyAnalysisState
    data class Done(val analysis: SkyAnalysis) : SkyAnalysisState
}

fun interface SkyAnalyzer {
    /** 失敗は例外にせず、求められなかった項目を null にして返す（コルーチンの取り消しだけはそのまま伝える）。 */
    suspend fun analyze(photo: PickedPhoto, edit: PhotoEdit, timeOfDay: TimeOfDay?): SkyAnalysis
}

/**
 * [SkyAnalyzer] の実装。端末の中だけで計算する（通信の部品を受け取らない：要件 1.8）。
 *
 * 失敗の記録の発生箇所は `SkyAnalyzer.analyze.` ＋ `image`・`colors`・`color_temperature`・`sky_type`。
 * 写真の場所と例外の本文は入れない（例外の本文には写真の場所が入りうるため：要件 5.3）。
 *
 * @param computeDispatcher 計算のスレッド（画面のスレッドを止めない：要件 7.6）。読み込みのスレッドは [loader] が決める
 * @param colorsOf 主な色の式。[temperatureOf]・[classify] と同じく、テストで一部だけの失敗を作るために差し替えられる
 */
class DefaultSkyAnalyzer(
    private val loader: EditedPixelsLoader,
    private val analytics: AnalyticsFacade,
    private val computeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val colorsOf: (SkyPixels) -> List<String> = { SkyColorMath.dominantColors(it) },
    private val temperatureOf: (SkyPixels) -> Int = { SkyColorMath.colorTemperature(it) },
    private val classify: (SkyPixels, TimeOfDay?) -> SkyClassification = { pixels, time -> SkyTypeRules.classify(pixels, time) },
) : SkyAnalyzer {

    override suspend fun analyze(photo: PickedPhoto, edit: PhotoEdit, timeOfDay: TimeOfDay?): SkyAnalysis {
        val base = attempt("image") {
            when (val loaded = loader.loadEdited(photo, edit, ANALYSIS_LONG_EDGE)) {
                is AppResult.Ok -> loaded.value
                is AppResult.Err -> {
                    analytics.logError(loaded.error, "$CONTEXT.image")
                    null
                }
            }
        } ?: return SkyAnalysis.NONE
        return withContext(computeDispatcher) {
            val pixels = attempt("image") { SkyPixels(base.pixels, base.width, base.height) } ?: return@withContext SkyAnalysis.NONE
            SkyAnalysis(
                classification = attempt("sky_type") { classify(pixels, timeOfDay) },
                colors = attempt("colors") { colorsOf(pixels) },
                colorTemperature = attempt("color_temperature") { temperatureOf(pixels) },
            )
        }
    }

    /** [block] の例外を記録して null にする。コルーチンの取り消しはそのまま伝える。 */
    private inline fun <T> attempt(stage: String, block: () -> T): T? =
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            analytics.logError(AppError.Unknown("sky analysis failed"), "$CONTEXT.$stage")
            null
        }

    companion object {
        /** 判定に使う絵の長辺（iOS の `ImageService` の色の計算と同じ 512）。 */
        const val ANALYSIS_LONG_EDGE = 512
        private const val CONTEXT = "SkyAnalyzer.analyze"
    }
}
