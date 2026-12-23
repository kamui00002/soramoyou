// ⭐️ 写真の 2 回押しのいいねの判定の単体テスト（iOS の HomeView の addLikeFromDoubleTap・doubleTapHeart の写し）
package com.yoshidometoru.soramoyou.feature.feed

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * 期待値の出どころ（iOS の Soramoyou/Views/HomeView.swift）
 * - 付けるだけ（付いていたら外さない）: addLikeFromDoubleTap の `guard !likeManager.isLiked(post.id) else { return }`
 * - ハートは毎回出す: handleDoubleTapLike（showDoubleTapHeart を、付いているかに関係なく呼ぶ）
 * - 見せておく長さ 700ms・出始めの大きさ 0.5・動きを減らすときは等倍: showDoubleTapHeart と doubleTapHeart の scaleEffect
 */
class DoubleTapLikeTest {

    @Test
    fun `まだ付いていなければ付け、もう付いていれば何もしない`() {
        // (いいね済みか, 期待する判定)
        val rows = listOf(
            false to DoubleTapLikeAction.ADD_LIKE,
            true to DoubleTapLikeAction.NONE,
        )
        for ((isLiked, expected) in rows) assertEquals(expected, doubleTapLikeAction(isLiked), "isLiked=$isLiked")
    }

    @Test
    fun `2回押しは付いていない投稿ではいいねの通り道を1回呼びハートも出す`() {
        val calls = mutableListOf<String>()
        handleDoubleTap(isLiked = false, onToggleLike = { calls += "toggle" }, onShowHeart = { calls += "heart" })
        assertEquals(listOf("heart", "toggle"), calls)
    }

    @Test
    fun `2回押しは付いている投稿ではいいねを呼ばず外さないが、ハートは出す`() {
        val calls = mutableListOf<String>()
        handleDoubleTap(isLiked = true, onToggleLike = { calls += "toggle" }, onShowHeart = { calls += "heart" })
        assertEquals(listOf("heart"), calls)
    }

    @Test
    fun `動きを減らすときは見せている間も隠れている間も等倍で、それ以外は隠れている間だけ半分から出る`() {
        // (見せているか, 動きを減らすか, 期待する大きさ)
        val rows = listOf(
            Triple(false, false, 0.5f),
            Triple(true, false, 1f),
            Triple(false, true, 1f),
            Triple(true, true, 1f),
        )
        for ((visible, reduce, expected) in rows) {
            assertEquals(expected, doubleTapHeartScale(visible, reduce), "visible=$visible reduce=$reduce")
        }
    }

    @Test
    fun `ハートの濃さは見せている間だけ1`() {
        assertEquals(1f, doubleTapHeartAlpha(true))
        assertEquals(0f, doubleTapHeartAlpha(false))
    }

    @Test
    fun `アニメーションの長さが0倍のときだけ動きを減らす`() {
        // (開発者向けオプションのアニメーター動作の長さ, 期待)
        val rows = listOf(0f to true, 0.5f to false, 1f to false, 10f to false)
        for ((scale, expected) in rows) assertEquals(expected, isMotionReduced(scale), "scale=$scale")
    }

    @Test
    fun `ハートを見せる長さは700ミリ秒`() {
        assertEquals(700L, DOUBLE_TAP_HEART_VISIBLE_MILLIS)
    }
}
