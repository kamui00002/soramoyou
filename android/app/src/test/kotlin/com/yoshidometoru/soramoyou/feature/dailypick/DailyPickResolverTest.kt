// ⭐️ 今日のおすすめの候補の分類（DailyPickResolver）の単体テスト（iOS: SoramoyouTests/DailyPickTests.swift の classify の部分の写し）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * 壊すと赤になる所（DailyPickResolver.kt）：
 * - 公開かの判定（visibility != PUBLIC）を外す → フォロワー限定・非公開・公開範囲が読めない投稿のテストが赤
 * - ブロックの判定（post.userId in blocked）を外す → ブロック中の投稿者のテストが赤
 * - 消した投稿の判定（post.postId in removed）を外す → 消した投稿のテストが赤
 * - classify(error) の PermissionDenied・NotFound を STOP 側に回す → 権限なし・見つからないのテストが赤
 * - classify(error) の else を SKIP にする → 通信の断のテストが赤（代役に回って「全員に同じ 1 枚」が崩れる）
 * - classify(lookup) の Unreadable を STOP にする → 変換できない投稿のテストが赤
 */
class DailyPickResolverTest {

    @Test
    fun `公開でブロックしていない投稿者の投稿は出す`() {
        // iOS: DailyPickTests.swift:116（blockedUserIds に別の人だけ）
        assertEquals(DailyPickOutcome.SHOW, DailyPickResolver.classify(testPost("p1", "u1"), setOf(Uid("other"))))
    }

    @Test
    fun `フォロワー限定の投稿は次へ`() {
        // iOS: :122（フォロー中なら読めてしまうので、端末でも確かめる）
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(testPost("p1", "u1", Visibility.FOLLOWERS), emptySet()))
    }

    @Test
    fun `非公開の投稿は次へ`() {
        // iOS: :128
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(testPost("p1", "u1", Visibility.PRIVATE), emptySet()))
    }

    @Test
    fun `公開範囲が読めない投稿は次へ`() {
        // iOS は公開に倒して出す（Post.swift:328-331）。Android は公開と決めつけない（DailyPickResolver の注記）
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(testPost("p1", "u1", null), emptySet()))
    }

    @Test
    fun `ブロック中の投稿者の投稿は次へ`() {
        // iOS: :134（blockedUserIds は u1 と u2）
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(testPost("p1", "u1"), setOf(Uid("u1"), Uid("u2"))))
    }

    @Test
    fun `自分が消した投稿は次へ`() {
        // iOS に対応物は無い（Android の追加）
        assertEquals(
            DailyPickOutcome.SKIP,
            DailyPickResolver.classify(testPost("p1", "u1"), emptySet(), removed = setOf(PostId("p1"))),
        )
        assertEquals(
            DailyPickOutcome.SHOW,
            DailyPickResolver.classify(testPost("p1", "u1"), emptySet(), removed = setOf(PostId("p2"))),
        )
    }

    @Test
    fun `権限なしと見つからないは次へ`() {
        // iOS: :142 notFound・:147 permissionDenied
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppError.NotFound))
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppError.PermissionDenied))
    }

    @Test
    fun `通信の断などの一時的な失敗は止める`() {
        // iOS: :159 unavailable（ネットワーク断に見立てた別の code）・:165 FirestoreServiceError 以外
        assertEquals(DailyPickOutcome.STOP, DailyPickResolver.classify(AppError.Network))
    }

    @Test
    fun `取得の結果は、削除済み・権限なし・変換できないが次へ、取得の失敗の種類で次へと止めるに分かれる`() {
        val blocked = emptySet<Uid>()
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppResult.Ok(PostLookup.Deleted), blocked))
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppResult.Ok(PostLookup.NoPermission), blocked))
        // iOS: :153 PostModelError は次へ（何度読み直しても直らない）
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppResult.Ok(PostLookup.Unreadable("x")), blocked))
        assertEquals(DailyPickOutcome.STOP, DailyPickResolver.classify(AppResult.Err(AppError.Network), blocked))
        assertEquals(DailyPickOutcome.SKIP, DailyPickResolver.classify(AppResult.Err(AppError.PermissionDenied), blocked))
        assertEquals(DailyPickOutcome.SHOW, DailyPickResolver.classify(AppResult.Ok(PostLookup.Found(testPost("p1", "u1"))), blocked))
        assertEquals(
            DailyPickOutcome.SKIP,
            DailyPickResolver.classify(AppResult.Ok(PostLookup.Found(testPost("p1", "u1"))), setOf(Uid("u1"))),
        )
    }
}
