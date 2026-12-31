// ⭐️ 今日のおすすめの計測を「同じ日の鍵でアプリが動いている間に 1 回」に抑える記録係（iOS: ViewModels/DailyPickViewModel.swift の DailyPickSessionLog）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.platform.EventName

/**
 * `daily_pick_shown`・`daily_pick_unavailable` を「同じ date_key でアプリが動いている間に 1 回」に抑える記録係。
 *
 * 画面の ViewModel は、ホームの履歴の 1 枚が作り直されると新しくなる（タブの行き来・プロセスの復元など）。
 * ViewModel の中の変数では守れないので、アプリが生きている間だけ覚えるこの記録係を [shared] で共有する
 * （iOS の DailyPickSessionLog.shared と同じ。ログアウトでは忘れない）。テストはケースごとに新しく作って渡す。
 */
internal class DailyPickSessionLog {

    /**
     * 記録済みの鍵（イベント名と date_key を「#」でつないだもの）。
     * date_key は yyyy-MM-dd、イベント名は英小文字と「_」だけなので、「#」でつないでも別の組と同じ鍵にならない。
     */
    private val markedKeys = HashSet<String>()

    /** まだ記録していなければ記録して true、記録済みなら false。画面の主スレッドからだけ呼ぶが、念のため同期する。 */
    @Synchronized
    fun markFirst(event: EventName, dateKey: String): Boolean = markedKeys.add(event.value + "#" + dateKey)

    companion object {
        /** アプリの中で 1 つの記録係（本番はこれを使う）。 */
        val shared: DailyPickSessionLog = DailyPickSessionLog()
    }
}
