// ⭐️ 空の自動判定の 1 回分（Kiro android-sky-analysis タスク 6.1・要件 1.7・5.6）
package com.yoshidometoru.soramoyou.feature.compose

import com.yoshidometoru.soramoyou.contract.edit.PhotoEdit
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.edit.WorkingPhoto
import com.yoshidometoru.soramoyou.data.image.SkyAnalysis
import com.yoshidometoru.soramoyou.data.image.SkyAnalysisState
import com.yoshidometoru.soramoyou.data.image.SkyAnalyzer
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** 判定の答えを決めるもの。どれか 1 つでも違えば判定し直す。[generation] は写真の一覧を作り直した回数（写しは毎回同じ場所に置かれるため）。 */
internal data class SkyKey(val generation: Int, val photo: WorkingPhoto, val edit: PhotoEdit, val timeOfDay: TimeOfDay?)

/**
 * 1 回の判定。[scope]（アプリの寿命）で走らせ、終わり・失敗・取りやめのどれでも [state] を `Running` のまま残さない
 * （投稿の処理が、来ない結果を上限まで待たないように）。
 */
internal class SkyAnalysisRun(val key: SkyKey, analyzer: SkyAnalyzer, scope: CoroutineScope) {
    private val mutableState = MutableStateFlow<SkyAnalysisState>(SkyAnalysisState.Running)
    val state: StateFlow<SkyAnalysisState> = mutableState.asStateFlow()

    /** 投稿の処理がこの結果を待っている。その間は取りやめない。画面のスレッドと [scope] のスレッドの両方が読み書きする。 */
    @Volatile
    var usedByPublish = false

    private val job: Job = scope.launch {
        val analysis = try {
            analyzer.analyze(key.photo.toPickedPhoto(0), key.edit, key.timeOfDay)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            SkyAnalysis.NONE // 部品は失敗を例外にしない約束。破られても投稿の画面を落とさない
        }
        mutableState.value = SkyAnalysisState.Done(analysis)
    }

    init {
        // 走り始める前に取りやめたときも届くように、job の中の finally でなくここで見る
        job.invokeOnCompletion { mutableState.compareAndSet(SkyAnalysisState.Running, SkyAnalysisState.Idle) }
    }

    fun cancelUnlessUsed() {
        if (!usedByPublish) job.cancel()
    }
}
