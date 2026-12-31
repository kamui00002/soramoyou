// ⭐️ 今日のおすすめの候補を 1 件ずつ見て「出す／次へ／止める」を決める純関数（iOS: Models/DailyPick.swift の DailyPickResolver）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.PostLookup

/** 候補 1 件を見た結果（iOS: DailyPickOutcome）。 */
internal enum class DailyPickOutcome {
    /** これをカードに出す。 */
    SHOW,

    /** 次の候補へ（削除済み・公開でない・壊れている・ブロック中の投稿者・自分が消した投稿）。 */
    SKIP,

    /** そこで止めて何も出さない（一時的な失敗。代役に回すと「全員に同じ 1 枚」が崩れるため）。 */
    STOP,
}

/** 候補の分類。Firestore にも画面にも触らない。 */
internal object DailyPickResolver {

    /**
     * 読めた投稿を分類する（iOS: classify(post:blockedUserIds:)）。
     *
     * 公開（[Visibility.PUBLIC]）で、ブロックしていない投稿者の、消していない投稿だけ [DailyPickOutcome.SHOW]。
     * フォロー中ならフォロワー限定の投稿も読めてしまうので、端末でも必ず公開かを確かめる。
     * 公開範囲が読めない（null）投稿も出さない（iOS は公開に倒して出すが、他人の書いた値を公開と決めつけない側に倒す）。
     *
     * @param blocked 見ている人がブロックしている投稿者。
     * @param removed 表示の途中で自分が消した投稿（iOS に対応物は無い。消した直後に、読み直しの途中の結果で戻らないようにする）。
     */
    fun classify(post: PostView, blocked: Set<Uid>, removed: Set<PostId> = emptySet()): DailyPickOutcome = when {
        post.visibility != Visibility.PUBLIC -> DailyPickOutcome.SKIP
        post.userId in blocked -> DailyPickOutcome.SKIP
        post.postId in removed -> DailyPickOutcome.SKIP
        else -> DailyPickOutcome.SHOW
    }

    /**
     * 読めなかった投稿を分類する（iOS: classify(error:)。PostAvailability.isUnavailable が真なら次へ、それ以外は止める）。
     * 権限なし・見つからないは「もう出せない投稿」なので次へ。通信の断などは一時的な失敗なので止める。
     */
    fun classify(error: AppError): DailyPickOutcome = when (error) {
        AppError.PermissionDenied, AppError.NotFound -> DailyPickOutcome.SKIP
        else -> DailyPickOutcome.STOP
    }

    /**
     * 投稿 1 件の取得の結果を分類する。削除済み・権限なし・変換できない投稿は次へ、取得の失敗は [classify] の誤りの種類で分ける。
     * 変換できない投稿を次へにするのは、何度読み直しても直らないので、1 件だけ飛ばす決まりのため（iOS: PostAvailability の注記）。
     */
    fun classify(lookup: AppResult<PostLookup>, blocked: Set<Uid>, removed: Set<PostId> = emptySet()): DailyPickOutcome = when (lookup) {
        is AppResult.Err -> classify(lookup.error)
        is AppResult.Ok -> when (val found = lookup.value) {
            is PostLookup.Found -> classify(found.post, blocked, removed)
            PostLookup.Deleted, PostLookup.NoPermission, is PostLookup.Unreadable -> DailyPickOutcome.SKIP
        }
    }
}
