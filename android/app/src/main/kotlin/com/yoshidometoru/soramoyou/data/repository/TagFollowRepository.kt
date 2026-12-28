// ⭐️ タグのフォローの読み取りと書き込み（Android のフォロー。要件 6・8）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.DocumentBuilders
import com.yoshidometoru.soramoyou.contract.document.ShapeContracts
import com.yoshidometoru.soramoyou.contract.document.TagChange
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.time.Clock
import java.time.Instant

/** タグのフォローと解除の結果。[LIMIT_REACHED] は、上限に達していたので何も書いていない。 */
enum class TagFollowWrite { FOLLOWED, LIMIT_REACHED, UNFOLLOWED }

/**
 * タグのフォロー（自分の `users/{uid}` の `followedTags`）の読み取りと書き込み。状態は持たない。
 *
 * タグは `#` を付けない、投稿に保存されたままの文字で渡す。大文字小文字・全角半角・前後の空白は変えずに、完全一致で比べる。
 * 読み取りの失敗は記録しない（呼び出し側が記録する）。書き込みの失敗はこの部品が記録する。
 */
interface TagFollowRepository {

    /** 自分が [tag] をフォローしているか。サーバーから読む。 */
    suspend fun isFollowing(tag: String): AppResult<Boolean>

    /**
     * [tag] のフォローを、望む状態 [desired] にそろえる。
     *
     * - フォロー：すでに含まれていれば、件数にかかわらず何も書かずに [TagFollowWrite.FOLLOWED]。
     *   含まれず上限（[TextLimits.FOLLOWED_TAGS_MAX]）に達していれば、何も書かずに [TagFollowWrite.LIMIT_REACHED]（失敗ではないので記録しない）
     * - 解除：1 件の削除と更新日時だけを書く
     * - 自分の `users` の文書が無ければ `NotFound`（文書は作らない）
     */
    suspend fun setFollowing(tag: String, desired: Boolean): AppResult<TagFollowWrite>
}

/**
 * [TagFollowRepository] の実装。
 *
 * 確かめることと書くことを 1 つのトランザクションで行うので、2 台で同時に押しても上限を超えない。
 *
 * @param currentUid いまログインしている人の uid（いなければ null）。呼ぶたびに読む。
 * @param clock 端末の時刻。1 回の書き込みで 1 度だけ読む。
 */
class DefaultTagFollowRepository(
    private val gateway: FirestoreWriteGateway,
    private val reader: FirestoreReader,
    private val analytics: AnalyticsFacade,
    private val currentUid: () -> Uid?,
    private val clock: Clock = Clock.systemUTC(),
    private val edits: FollowEdits = FollowEdits(),
) : TagFollowRepository {

    override suspend fun isFollowing(tag: String): AppResult<Boolean> {
        val me = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        return when (val result = reader.get(DocRef.user(me), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(tag in followedTagsOf(result.value))
        }
    }

    override suspend fun setFollowing(tag: String, desired: Boolean): AppResult<TagFollowWrite> {
        val context = if (desired) FOLLOW_CONTEXT else UNFOLLOW_CONTEXT
        val me = currentUid()
        if (me == null) {
            // 入口の「未ログイン」の断りと同じ扱いで記録して返す
            analytics.logError(AppError.PermissionDenied, context)
            return AppResult.Err(AppError.PermissionDenied)
        }
        val ref = DocRef.user(me)
        // 時刻はトランザクションの外で 1 回だけ読む（中身は SDK にやり直されることがあるため）
        val now = Instant.now(clock)

        val result = gateway.transaction(WriteCapability.FOLLOW) {
            // 文書が無いことは、例外でなく null で外へ伝える（例外は SDK に包まれて、失敗の種類が変わりうるため）
            val user = get(ref) ?: return@transaction null
            val followed = followedTagsOf(user)
            when {
                !desired -> {
                    update(ref, ShapeContracts.USER_FOLLOWED_TAGS, DocumentBuilders.followedTags(TagChange.Unfollow(tag), now))
                    TagFollowWrite.UNFOLLOWED
                }
                // 含まれるかを件数より先に見る：上限いっぱいでも、フォロー済みのタグは成功にする
                tag in followed -> TagFollowWrite.FOLLOWED
                followed.size >= TextLimits.FOLLOWED_TAGS_MAX -> TagFollowWrite.LIMIT_REACHED
                else -> {
                    update(ref, ShapeContracts.USER_FOLLOWED_TAGS, DocumentBuilders.followedTags(TagChange.Follow(tag), now))
                    TagFollowWrite.FOLLOWED
                }
            }
        }

        val settled = when (result) {
            is AppResult.Err -> result
            is AppResult.Ok -> result.value?.let { AppResult.Ok(it) } ?: AppResult.Err(AppError.NotFound)
        }
        when (settled) {
            is AppResult.Err -> analytics.recordForwardedWriteFailure(settled.error, context)
            // 上限で断ったときは、フォローは変わっていない
            is AppResult.Ok -> if (settled.value != TagFollowWrite.LIMIT_REACHED) edits.bump()
        }
        return settled
    }

    /**
     * フォロー中のタグ。項目が無いか配列でなければ 0 件とみなす。
     * 文字列でない要素も捨てずに残す（件数には数え、どのタグとも一致しない）。
     */
    private fun followedTagsOf(user: RawDocument?): List<Any?> = user?.data?.get(FIELD_FOLLOWED_TAGS) as? List<*> ?: emptyList()

    private companion object {
        const val FIELD_FOLLOWED_TAGS = "followedTags"

        /** 記録の発生箇所（`クラス名.メソッド名`）。 */
        const val FOLLOW_CONTEXT = "TagFollowRepository.follow"
        const val UNFOLLOW_CONTEXT = "TagFollowRepository.unfollow"
    }
}
