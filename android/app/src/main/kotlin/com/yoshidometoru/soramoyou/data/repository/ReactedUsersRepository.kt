// ⭐️ 自分の最近の投稿にいいねした人の読み取りと、人ごとのまとめ（android-reacted-users 条件 2・3・8・9。iOS: ViewModels/ReactedUsersViewModel.swift）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.LikeView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import java.time.Instant

/**
 * いいねしてくれた 1 人。
 *
 * @property reactionCount この人のいいねの件数（読んだいいねの文書から数える。投稿の `likesCount` は使わない）。
 * @property latestReactedAt 最後にいいねした日時。並べるのに使う。
 */
data class ReactedUser(val uid: Uid, val reactionCount: Int, val latestReactedAt: Instant)

/**
 * 読んだ結果。
 *
 * @property users いいねしてくれた人（自分は除いてある。ブロックした人は除いていない）。
 * @property postWindow いいねを調べた投稿の数。
 * @property likeCount 読んだいいねの文書の数（自分の分と、読めずに飛ばした分も含む）。[QuerySpec.LikesOnPosts.LIMIT] なら数え漏らしている。
 */
data class ReactedUsers(val users: List<ReactedUser>, val postWindow: Int, val likeCount: Int)

/** 自分の最近の投稿にいいねした人の読み取り。 */
interface ReactedUsersRepository {
    /** [me] の最近の投稿へのいいねを読み、人ごとにまとめる。失敗は記録しないので、呼んだ側が記録する。 */
    suspend fun load(me: Uid): AppResult<ReactedUsers>
}

/**
 * [ReactedUsersRepository] の実装。自分の投稿を 1 ページ読み、その投稿たちへのいいねを 1 回で読む。どちらもサーバーから読む
 * （端末に残った分を読んで「0 件で成功」にしないため）。
 *
 * 投稿は表示用の型に変換しない。公開以外の投稿は写真の URL が空で保存されていて、変換すると落ちるため。
 *
 * @param reportUnreadable 読めずに飛ばしたいいねの理由を、端末のログに残す口。文書の ID には uid が入るので渡さない。
 */
class DefaultReactedUsersRepository(
    private val reader: FirestoreReader,
    private val reportUnreadable: (reason: String) -> Unit,
) : ReactedUsersRepository {

    override suspend fun load(me: Uid): AppResult<ReactedUsers> {
        val postIds = when (val posts = reader.query(QuerySpec.OwnPosts(me, after = null), ReadSource.SERVER)) {
            is AppResult.Err -> return posts
            is AppResult.Ok -> reactionTargetsOf(posts.value.documents)
        }
        if (postIds.isEmpty()) return AppResult.Ok(ReactedUsers(emptyList(), postWindow = 0, likeCount = 0))
        return when (val result = reader.query(QuerySpec.LikesOnPosts(postIds), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> {
                val documents = result.value.documents
                val likes = documents.mapNotNull { document ->
                    LikeView.from(document).also { if (it == null) reportUnreadable(REASON_MALFORMED_LIKE) }
                }
                AppResult.Ok(ReactedUsers(reactedUsersOf(likes, excluding = me), postIds.size, documents.size))
            }
        }
    }

    internal companion object {
        /** いいねを飛ばした理由：人・投稿・日時のどれかが無いか、形が違う。 */
        const val REASON_MALFORMED_LIKE = "malformedLike"
    }
}

/**
 * いいねを調べる投稿：新しい順の [documents] から非公開を除いた、先頭 [QuerySpec.MAX_ANY_OF] 件。
 * 非公開には他人の新しいいいねが付かないので、枠を使わせない。公開範囲が無い・知らない値の投稿は、iOS と同じく公開として扱う。
 */
internal fun reactionTargetsOf(documents: List<RawDocument>): List<PostId> =
    documents
        .filter { Visibility.fromRaw(it.data["visibility"] as? String) != Visibility.PRIVATE }
        .take(QuerySpec.MAX_ANY_OF)
        .map { PostId(it.id) }

/** いいねを人ごとにまとめる。[excluding]（自分）は除き、最後にいいねした日時の新しい順、同じ日時は uid の昇順に並べる。 */
internal fun reactedUsersOf(likes: List<LikeView>, excluding: Uid): List<ReactedUser> =
    likes
        .filter { it.userId != excluding }
        .groupBy { it.userId }
        .map { (uid, own) -> ReactedUser(uid, own.size, own.maxOf { it.createdAt }) }
        .sortedWith(compareByDescending<ReactedUser> { it.latestReactedAt }.thenBy { it.uid.value })
