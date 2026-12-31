// ⭐️ 今日のおすすめの 1 日分の読み取りのモデル（組1。iOS: Models/DailyPick.swift）
package com.yoshidometoru.soramoyou.data.model

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.write.DocRef

/**
 * 今日のおすすめの 1 日分（Firestore `dailyPicks/{yyyy-MM-dd}`。書くのはサーバーだけ）。
 *
 * @property dateKey 文書の ID（yyyy-MM-dd）。
 * @property postIds 候補の投稿。先頭が主役で、出せないときに次を見る。1 件以上・重複なし・最大 [MAX_CANDIDATES] 件。
 */
data class DailyPickView(val dateKey: String, val postIds: List<PostId>) {
    companion object {
        /** 端末で見る候補の上限（iOS: DailyPick.swift の maxCandidates）。 */
        const val MAX_CANDIDATES: Int = 5

        /**
         * 文書から作る（iOS の DailyPick.parse と同じ規則）。文字列でない・投稿の ID に使えない（[DocRef.isUsableId]）要素は飛ばし、前後の空白を除き、
         * 重複は最初の 1 つだけ残して、先頭から [MAX_CANDIDATES] 件まで。`postIds` が配列でないか、使える ID が 1 件も無ければ null。
         */
        fun from(raw: RawDocument): DailyPickView? {
            val ids = (raw.data["postIds"] as? List<*>)
                .orEmpty()
                .filterIsInstance<String>()
                .map { it.trim() }
                .filter { DocRef.isUsableId(it) }
                .distinct()
                .take(MAX_CANDIDATES)
            return if (ids.isEmpty()) null else DailyPickView(raw.id, ids.map(::PostId))
        }
    }
}
