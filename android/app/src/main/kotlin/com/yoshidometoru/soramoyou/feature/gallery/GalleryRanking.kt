// ⭐️ ギャラリーの週間・月間ランキングの集計（Compose と Firebase から離した純粋な計算。iOS: Services/RankingAggregator.swift）
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.model.PostView
import java.time.Duration
import java.time.Instant

/**
 * ランキングの集計期間。カレンダー区切りでなく「開いた時点から直近 N 日」のスライド窓にする
 * （期間の始めにランキングが空になるのを避けるため。iOS: RankingAggregator.swift:28-54 と同じ）。
 *
 * @property raw 計測（`ranking_loaded` の `period`）に送る値。iOS の rawValue と同じ。
 * @property days 集計する日数。
 */
enum class RankingPeriod(val raw: String, val days: Long) {
    /** 週間ランキング（直近 7 日）。 */
    WEEKLY("weekly", 7),

    /** 月間ランキング（直近 30 日）。 */
    MONTHLY("monthly", 30),
    ;

    /** 集計窓の開始時刻（[now] から [days] 日さかのぼった時刻。iOS: `windowStart(now:)`）。 */
    fun windowStart(now: Instant): Instant = now.minus(Duration.ofDays(days))
}

/**
 * ランキングの 1 件。
 *
 * @property rank 順位（1 始まり。同じいいね数は同順位で、次の順位は人数分とばす＝1, 2, 2, 4 の競技方式）。
 * @property post 対象の投稿。
 * @property likeCount 期間中に付いたいいね数（投稿者本人のいいねは除く）。
 */
data class RankedPost(val rank: Int, val post: PostView, val likeCount: Int) {
    val postId: PostId get() = post.postId
}

/**
 * ランキングの取得結果（iOS: RankingService.swift の RankingResult）。
 *
 * @property entries 順位付きの投稿（順位の昇順）。
 * @property likeCount 集計に使ったいいねの件数（計測用）。
 * @property isTruncated いいねの読み取り上限に達したか（true なら期間の古い側のいいねを数え漏らしている）。
 * @property fetchedAt 集計した時刻（キャッシュの有効期限の判定に使う）。
 */
data class RankingResult(
    val period: RankingPeriod,
    val entries: List<RankedPost>,
    val likeCount: Int,
    val isTruncated: Boolean,
    val fetchedAt: Instant,
)

/**
 * 投稿ごとに束ねた「期間中のいいね」。
 *
 * @property likedAtByUserId いいねした人 → いいねした時刻（`likes` の文書 ID が `{userId}_{postId}` なので 1 人 1 件）。
 */
data class RankingCandidate(val postId: PostId, val likedAtByUserId: Map<Uid, Instant>) {
    /** 投稿者本人のいいねも含めた件数（投稿を取得する前の暫定値）。 */
    val rawLikeCount: Int get() = likedAtByUserId.size

    /** いちばん新しいいいねの時刻（同数のときの並びに使う）。1 件も無ければ最小の時刻。 */
    val latestLikedAt: Instant get() = likedAtByUserId.values.maxOrNull() ?: Instant.MIN
}

/** ランキング集計の純関数（iOS: RankingAggregator。テストは iOS の RankingAggregatorTests と同じ内容を GalleryRankingAggregatorTest に写した）。 */
object RankingAggregator {

    /** ランキングに出す最大件数（ギャラリーの 1 ページ分と同じ。iOS: RankingService.rankingLimit）。 */
    const val RANKING_LIMIT: Int = 30

    /** 並び順：いいね数の降順 → 最新のいいねが新しい順 → postId の昇順（iOS: isOrderedBefore）。 */
    private val CANDIDATE_ORDER: Comparator<RankingCandidate> =
        compareByDescending<RankingCandidate> { it.rawLikeCount }
            .thenByDescending { it.latestLikedAt }
            .thenBy { it.postId.value }

    /**
     * いいねを投稿ごとに束ね、暫定いいね数の多い順に並べる（iOS: `candidates(from:)`）。
     * 同じ人・同じ投稿のいいねが重複していても 1 件として数え、新しい方の時刻を残す。
     */
    fun candidates(likes: List<LikeView>): List<RankingCandidate> {
        val grouped = LinkedHashMap<PostId, MutableMap<Uid, Instant>>()
        for (like in likes) {
            val likers = grouped.getOrPut(like.postId) { mutableMapOf() }
            val existing = likers[like.userId]
            if (existing != null && existing >= like.createdAt) continue
            likers[like.userId] = like.createdAt
        }
        return grouped.map { (postId, likers) -> RankingCandidate(postId, likers.toMap()) }.sortedWith(CANDIDATE_ORDER)
    }

    /**
     * 取得済みの投稿を使って最終的な順位を作る（iOS: `rank(candidates:posts:blockedUserIds:limit:)`）。
     *
     * 入れない投稿：
     * - 取得できなかった投稿（[posts] に無い）
     * - 公開範囲が公開でない投稿。iOS は `visibility` が欠落・未知のときも公開として読むが（Post.swift:328-331）、
     *   Android は null のまま持つので、ここでは [Visibility.PUBLIC] と確かに分かるものだけを入れる
     * - [blockedUserIds] の人の投稿（順位を詰めて表示する＝欠番を作らない）
     * - 投稿者本人のいいねを除くと 0 件になる投稿
     */
    fun rank(
        candidates: List<RankingCandidate>,
        posts: Map<PostId, PostView>,
        blockedUserIds: Set<Uid>,
        limit: Int,
    ): List<RankedPost> {
        if (limit <= 0) return emptyList()

        // 投稿者本人のいいねを除いた候補を作り直す（自分の投稿への自いいねは数えない）
        val eligible = candidates.mapNotNull { candidate ->
            val post = posts[candidate.postId] ?: return@mapNotNull null
            if (post.visibility != Visibility.PUBLIC || post.userId in blockedUserIds) return@mapNotNull null
            val likers = candidate.likedAtByUserId - post.userId
            if (likers.isEmpty()) return@mapNotNull null
            RankingCandidate(candidate.postId, likers) to post
        }

        val sorted = eligible
            .sortedWith { left, right -> CANDIDATE_ORDER.compare(left.first, right.first) }
            .take(limit)

        // 競技方式の順位（同数は同順位、次の順位は人数分とばす）
        val result = ArrayList<RankedPost>(sorted.size)
        sorted.forEachIndexed { index, (candidate, post) ->
            val count = candidate.rawLikeCount
            val previous = result.lastOrNull()
            val rank = if (previous != null && previous.likeCount == count) previous.rank else index + 1
            result += RankedPost(rank, post, count)
        }
        return result
    }

    /**
     * まだ投稿を取得していない候補の中に、いまの順位表へ割り込める候補が残っているか（iOS: `shouldFetchMore`）。
     * 投稿者本人のいいねを除くと件数は「暫定値 − 1」まで下がりうるので、暫定値の多い順に少しずつ取得し、
     * これ以上取っても順位表が変わらない所で止める。境界で同数の候補は取りに行かない（読み取りが膨らむため）。
     *
     * @param nextCandidate 次に取得する予定の候補（null＝候補が尽きた）。
     */
    fun shouldFetchMore(ranked: List<RankedPost>, nextCandidate: RankingCandidate?, limit: Int): Boolean {
        val next = nextCandidate ?: return false
        val boundary = ranked.lastOrNull()?.likeCount
        // 順位表がまだ埋まっていないなら、候補がある限り取りに行く
        if (ranked.size < limit || boundary == null) return true
        return next.rawLikeCount > boundary
    }
}

/** ランキングを使い回す時間（5 分。iOS: GalleryViewModel.rankingCacheLifetime）。チップで週間・月間・新着を行き来しても、いいねを読み直さないため。 */
val RANKING_CACHE_LIFETIME: Duration = Duration.ofMinutes(5)

/**
 * 集計済みのランキングを、まだ使い回してよいか（iOS: GalleryViewModel.loadRanking の判定）。
 * 集計した時刻より後ろに時計が戻っていたとき（[fetchedAt] が [now] より未来）は、iOS は使い回し続けるが、
 * 端末の時計が数日戻ると古い順位を出し続けてしまうので、ここでは古いものとして読み直す。
 */
fun isRankingCacheFresh(fetchedAt: Instant, now: Instant): Boolean {
    val age = Duration.between(fetchedAt, now)
    return !age.isNegative && age < RANKING_CACHE_LIFETIME
}

/**
 * 順位の表示用の並び（iOS: `rankingDisplayEntries`）。「いま [posts] に残っている投稿だけ」を「[posts] の並び順」で返す。
 * ブロックや削除で [posts] から消えた投稿は、ここでも消える。順位は詰め直さず、集計時の順位のまま出す。
 * 順位表に対応する項目が無い投稿は並べない。
 */
fun rankingDisplayEntries(posts: List<PostView>, result: RankingResult?): List<RankedPost> {
    if (result == null) return emptyList()
    val byPost = result.entries.associateBy { it.postId }
    return posts.mapNotNull { byPost[it.postId] }
}
