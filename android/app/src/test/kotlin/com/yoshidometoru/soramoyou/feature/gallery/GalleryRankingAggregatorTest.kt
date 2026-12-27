// ⭐️ ギャラリーのランキング集計（期間・束ね・順位・取りに行く判定・使い回し）の単体テスト。期待値は iOS の RankingAggregatorTests から写した
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class GalleryRankingAggregatorTest {

    private fun rank(likes: List<LikeView>, posts: Map<PostId, PostView>, blocked: Set<Uid> = emptySet(), limit: Int = 30): List<RankedPost> =
        RankingAggregator.rank(RankingAggregator.candidates(likes), posts, blocked, limit)

    private fun postMap(vararg posts: PostView): Map<PostId, PostView> = posts.associateBy { it.postId }

    // ── 期間（RankingAggregatorTests.swift:17-27）──

    @Test
    fun `週間は7日さかのぼり、月間は30日さかのぼる`() {
        assertEquals(Duration.ofDays(7), Duration.between(RankingPeriod.WEEKLY.windowStart(GALLERY_NOW), GALLERY_NOW))
        assertEquals(Duration.ofDays(30), Duration.between(RankingPeriod.MONTHLY.windowStart(GALLERY_NOW), GALLERY_NOW))
        assertEquals("weekly", RankingPeriod.WEEKLY.raw)
        assertEquals("monthly", RankingPeriod.MONTHLY.raw)
    }

    // ── 束ね（:29-71）──

    @Test
    fun `いいねを投稿ごとに束ね、多い順に並べる。同数なら最新のいいねが新しい方が先`() {
        val likes = listOf(
            galleryLike("u1", "A", 10),
            galleryLike("u2", "B", 20),
            galleryLike("u3", "B", 30),
            galleryLike("u4", "C", 5),
        )

        val candidates = RankingAggregator.candidates(likes)

        assertEquals(listOf("B", "C", "A"), candidates.map { it.postId.value })
        assertEquals(listOf(2, 1, 1), candidates.map { it.rawLikeCount })
    }

    @Test
    fun `同じ人の同じ投稿へのいいねが重なっても1件として数え、新しい時刻を残す`() {
        val candidates = RankingAggregator.candidates(listOf(galleryLike("u1", "A", 10), galleryLike("u1", "A", 5)))

        assertEquals(1, candidates.size)
        assertEquals(1, candidates.single().rawLikeCount)
        assertEquals(GALLERY_NOW.minusSeconds(5 * 60), candidates.single().latestLikedAt)
    }

    @Test
    fun `古い方が後から来ても新しい時刻を残す`() {
        val candidates = RankingAggregator.candidates(listOf(galleryLike("u1", "A", 5), galleryLike("u1", "A", 10)))

        assertEquals(GALLERY_NOW.minusSeconds(5 * 60), candidates.single().latestLikedAt)
    }

    @Test
    fun `いいね数も時刻も同じなら投稿IDの昇順で、実行ごとに並びが変わらない`() {
        val likes = listOf(galleryLike("u1", "Z", 10), galleryLike("u2", "M", 10), galleryLike("u3", "A", 10))

        assertEquals(listOf("A", "M", "Z"), RankingAggregator.candidates(likes).map { it.postId.value })
    }

    // ── 順位（:73-208）──

    @Test
    fun `投稿者本人のいいねは数えない`() {
        val likes = listOf(galleryLike("ownerA", "A", 1), galleryLike("u1", "A", 2), galleryLike("u2", "B", 3), galleryLike("u3", "B", 4))

        val ranked = rank(likes, postMap(galleryPost("A", "ownerA"), galleryPost("B", "ownerB")))

        assertEquals(listOf("B", "A"), ranked.map { it.postId.value })
        assertEquals(listOf(2, 1), ranked.map { it.likeCount })
    }

    @Test
    fun `本人のいいねしか無い投稿は順位に入れない`() {
        assertTrue(rank(listOf(galleryLike("ownerA", "A", 1)), postMap(galleryPost("A", "ownerA"))).isEmpty())
    }

    @Test
    fun `公開の投稿だけを順位に入れる`() {
        val likes = listOf(
            galleryLike("u1", "public", 1),
            galleryLike("u1", "followers", 1),
            galleryLike("u2", "followers", 2),
            galleryLike("u1", "private", 1),
        )
        val posts = postMap(
            galleryPost("public", "o1", Visibility.PUBLIC),
            galleryPost("followers", "o2", Visibility.FOLLOWERS),
            galleryPost("private", "o3", Visibility.PRIVATE),
        )

        assertEquals(listOf("public"), rank(likes, posts).map { it.postId.value })
    }

    @Test
    fun `公開範囲が読めなかった投稿は入れない（iOSは公開に倒すが、Androidは確かなものだけ）`() {
        val likes = listOf(galleryLike("u1", "unknown", 1))

        assertTrue(rank(likes, postMap(galleryPost("unknown", "o", visibility = null))).isEmpty())
    }

    @Test
    fun `取得できなかった投稿は順位に入れない`() {
        val likes = listOf(galleryLike("u1", "deleted", 1), galleryLike("u2", "deleted", 1), galleryLike("u1", "A", 1))

        val ranked = rank(likes, postMap(galleryPost("A", "o1")))

        assertEquals(listOf("A"), ranked.map { it.postId.value })
        assertEquals(1, ranked.single().rank)
    }

    @Test
    fun `ブロックした人の投稿は順位に入れず、順位を詰める`() {
        val likes = listOf(galleryLike("u1", "A", 1), galleryLike("u2", "A", 1), galleryLike("u1", "B", 1))
        val posts = postMap(galleryPost("A", "blocked"), galleryPost("B", "o1"))

        val ranked = rank(likes, posts, blocked = setOf(Uid("blocked")))

        assertEquals(listOf("B"), ranked.map { it.postId.value })
        assertEquals(1, ranked.single().rank)
    }

    @Test
    fun `同数は同順位で、次の順位は人数分とばす（1・2・2・4）`() {
        val likes = listOf(
            galleryLike("u1", "A", 1), galleryLike("u2", "A", 1), galleryLike("u3", "A", 1),
            galleryLike("u1", "B", 2), galleryLike("u2", "B", 2),
            galleryLike("u1", "C", 3), galleryLike("u2", "C", 3),
            galleryLike("u1", "D", 4),
        )
        val posts = postMap(*listOf("A", "B", "C", "D").map { galleryPost(it, "o") }.toTypedArray())

        val ranked = rank(likes, posts)

        assertEquals(listOf("A", "B", "C", "D"), ranked.map { it.postId.value })
        assertEquals(listOf(1, 2, 2, 4), ranked.map { it.rank })
    }

    @Test
    fun `件数の上限で切る`() {
        val likes = (0 until 5).map { galleryLike("u1", "P$it", it.toLong()) }
        val posts = postMap(*(0 until 5).map { galleryPost("P$it", "o") }.toTypedArray())

        val ranked = rank(likes, posts, limit = 3)

        assertEquals(3, ranked.size)
        // 同数なので、いいねが新しい順
        assertEquals(listOf("P0", "P1", "P2"), ranked.map { it.postId.value })
        assertTrue(rank(likes, posts, limit = 0).isEmpty())
    }

    @Test
    fun `本人のいいねを除くと並びが入れ替わり、同数なら同順位になる`() {
        // 暫定では A(2) > B(1) だが、A の 1 件は本人 → A(1) と B(1) の同数になり、いいねが新しい B が先に来る
        val likes = listOf(galleryLike("ownerA", "A", 1), galleryLike("u1", "A", 30), galleryLike("u2", "B", 10))
        val posts = postMap(galleryPost("A", "ownerA"), galleryPost("B", "ownerB"))

        val ranked = rank(likes, posts)

        assertEquals(listOf("B", "A"), ranked.map { it.postId.value })
        assertEquals(listOf(1, 1), ranked.map { it.rank })
    }

    // ── 取りに行く判定（:210-232）──

    @Test
    fun `順位表が埋まっていないあいだは、候補がある限り取りに行く`() {
        val next = RankingCandidate(PostId("X"), mapOf(Uid("u1") to GALLERY_NOW))

        assertTrue(RankingAggregator.shouldFetchMore(emptyList(), next, limit = 30))
    }

    @Test
    fun `候補が尽きたら取りに行かない`() {
        assertFalse(RankingAggregator.shouldFetchMore(emptyList(), null, limit = 30))
    }

    @Test
    fun `埋まった順位表の境界を超えうる候補だけ取りに行き、同数は取りに行かない`() {
        val ranked = listOf(rankedEntry(1, "A", 2))
        val beats = RankingCandidate(PostId("X"), mapOf(Uid("u1") to GALLERY_NOW, Uid("u2") to GALLERY_NOW, Uid("u3") to GALLERY_NOW))
        val ties = RankingCandidate(PostId("Y"), mapOf(Uid("u1") to GALLERY_NOW, Uid("u2") to GALLERY_NOW))

        assertTrue(RankingAggregator.shouldFetchMore(ranked, beats, limit = 1))
        assertFalse(RankingAggregator.shouldFetchMore(ranked, ties, limit = 1))
    }

    // ── 使い回し（GalleryRankingTests.swift:137-157 の 5 分）──

    @Test
    fun `ランキングは集計から5分未満なら使い回し、5分以上なら読み直す`() {
        assertTrue(isRankingCacheFresh(GALLERY_NOW, GALLERY_NOW.plusSeconds(5 * 60 - 1)))
        assertFalse(isRankingCacheFresh(GALLERY_NOW, GALLERY_NOW.plusSeconds(5 * 60)))
        assertFalse(isRankingCacheFresh(GALLERY_NOW, GALLERY_NOW.plusSeconds(5 * 60 + 1)))
    }

    @Test
    fun `端末の時計が集計より前に戻っていたら使い回さない（iOSは使い回し続ける）`() {
        assertFalse(isRankingCacheFresh(GALLERY_NOW, GALLERY_NOW.minusSeconds(1)))
    }

    // ── 表示用の並び（GalleryRankingTests.swift:201-236）──

    @Test
    fun `表示用の並びは、いま投稿に残っているものだけを投稿の順で返し、順位は詰め直さない`() {
        val result = RankingResult(
            RankingPeriod.WEEKLY,
            listOf(rankedEntry(1, "A", 5), rankedEntry(2, "B", 4), rankedEntry(3, "C", 3)),
            likeCount = 12,
            isTruncated = false,
            fetchedAt = GALLERY_NOW,
        )
        val posts = listOf(galleryPost("A", "owner-A"), galleryPost("C", "owner-C"))

        val entries = rankingDisplayEntries(posts, result)

        assertEquals(listOf("A", "C"), entries.map { it.postId.value })
        assertEquals(listOf(1, 3), entries.map { it.rank })
    }

    @Test
    fun `ランキングが無ければ表示用の並びは空`() {
        assertTrue(rankingDisplayEntries(listOf(galleryPost("A")), null).isEmpty())
    }
}
