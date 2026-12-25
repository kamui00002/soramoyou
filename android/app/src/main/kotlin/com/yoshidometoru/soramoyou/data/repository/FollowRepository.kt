// ⭐️ フォローの読み取りと、「押した結果どうなってほしいか」を指定する書き込み（Android のフォロー。要件 1・3・5・8）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.DocumentBuilders
import com.yoshidometoru.soramoyou.contract.document.ShapeContracts
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.RawPage
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.time.Clock
import java.time.Instant

/**
 * フォローの読み取りと書き込み。状態は持たない（全画面で共有する状態は FollowStateStore の仕事）。
 *
 * - 読み取りは全てサーバーから行う。端末のキャッシュを読むと、通信が切れたときに「0 件で成功」や「未フォロー」に化けるため
 * - 読み取りの失敗は記録しない（呼び出し側が記録する）。書き込みの失敗はこの部品が記録するので、呼び出し側は記録し直さない
 * - 人数（`followersCount`・`followingCount`）は書かない。サーバーが数え直す
 * - ログインしていなければ、読み書きとも `PermissionDenied` を返す
 */
interface FollowRepository {

    /** 自分が [target] をフォローしているか。 */
    suspend fun isFollowing(target: Uid): AppResult<Boolean>

    /**
     * [target] へのフォローを、望む状態 [desired]（true＝フォロー中）にそろえる。トグルではないので、表示が古くても逆には動かない。
     * すでに望む状態なら何も書かず [FollowWrite.UNCHANGED] を返す。
     */
    suspend fun setFollowing(target: Uid, desired: Boolean): AppResult<FollowWrite>

    /** [follower] から自分へのフォローを消す。自分から [follower] へのフォローと、ブロックには触れない。 */
    suspend fun removeFollower(follower: Uid): AppResult<FollowWrite>

    /** [owner] のフォロワーまたはフォロー中を、新しい順に 1 ページ読む。[after] が null なら先頭から。 */
    suspend fun page(kind: FollowListKind, owner: Uid, after: RawCursor?): AppResult<FollowPage>

    /**
     * 自分がフォローしている人（新しい順に最大 [OWN_FOLLOWING_MAX_PAGES] ページ分）。一覧の行のボタンを決めるのに使う。
     * 1 回でも読めなければ全体を `Err` にする（一部だけを返すと、読めなかった人を「未フォロー」と見せてしまうため）。
     */
    suspend fun ownFollowing(): AppResult<Set<Uid>>

    companion object {
        /** [ownFollowing] が続けて読むページ数の上限（30 件 × 5 ＝ 150 人）。 */
        const val OWN_FOLLOWING_MAX_PAGES: Int = 5
    }
}

/**
 * [FollowRepository] の実装。書き込みは必ず [gateway]、読み取りは [reader] を通す。
 *
 * @param currentUid いまログインしている人の uid（いなければ null）。呼ぶたびに読む。
 * @param reportUnreadable 読めずに飛ばしたフォロー文書の、一覧の種類と理由の定数を残す口（本番は Logcat の警告）。
 *   フォロー文書の ID とパスは 2 人の uid でできているので、渡せない形にしてある。
 * @param clock 端末の時刻。1 回の書き込みで 1 度だけ読む。
 */
class DefaultFollowRepository(
    private val gateway: FirestoreWriteGateway,
    private val reader: FirestoreReader,
    private val analytics: AnalyticsFacade,
    private val currentUid: () -> Uid?,
    private val reportUnreadable: (kind: FollowListKind, reason: String) -> Unit,
    private val clock: Clock = Clock.systemUTC(),
) : FollowRepository {

    override suspend fun isFollowing(target: Uid): AppResult<Boolean> {
        val me = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        return exists(DocRef.follow(follower = me, followee = target))
    }

    override suspend fun setFollowing(target: Uid, desired: Boolean): AppResult<FollowWrite> {
        val context = if (desired) FOLLOW_CONTEXT else UNFOLLOW_CONTEXT
        val me = currentUid() ?: return refuseNotSignedIn(context)
        val ref = DocRef.follow(follower = me, followee = target)
        // 時刻はトランザクションの外で 1 回だけ読む（中身は SDK にやり直されることがあり、やり直すたびに値が変わらないように）
        val now = Instant.now(clock)

        val result = gateway.transaction(WriteCapability.FOLLOW) {
            val following = get(ref) != null
            when {
                desired && !following -> {
                    create(ref, ShapeContracts.FOLLOW_CREATE, DocumentBuilders.followCreate(me, target, now))
                    FollowWrite.CHANGED
                }
                !desired && following -> {
                    delete(ref)
                    FollowWrite.CHANGED
                }
                else -> FollowWrite.UNCHANGED
            }
        }
        return settle(result, ref, desired, context)
    }

    override suspend fun removeFollower(follower: Uid): AppResult<FollowWrite> {
        val me = currentUid() ?: return refuseNotSignedIn(REMOVE_FOLLOWER_CONTEXT)
        // 向きが逆：フォローしている側が相手、されている側が自分
        val ref = DocRef.follow(follower = follower, followee = me)

        val result = gateway.transaction(WriteCapability.FOLLOW) {
            if (get(ref) == null) {
                FollowWrite.UNCHANGED
            } else {
                delete(ref)
                FollowWrite.CHANGED
            }
        }
        return settle(result, ref, desired = false, context = REMOVE_FOLLOWER_CONTEXT)
    }

    override suspend fun page(kind: FollowListKind, owner: Uid, after: RawCursor?): AppResult<FollowPage> =
        when (val result = reader.query(QuerySpec.Follows(kind, owner, after), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(followPageOf(kind, result.value, reportUnreadable))
        }

    override suspend fun ownFollowing(): AppResult<Set<Uid>> {
        val me = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        val following = mutableSetOf<Uid>()
        var after: RawCursor? = null
        repeat(FollowRepository.OWN_FOLLOWING_MAX_PAGES) {
            when (val result = page(FollowListKind.FOLLOWING, me, after)) {
                is AppResult.Err -> return result
                is AppResult.Ok -> {
                    result.value.rows.mapTo(following) { it.uid }
                    if (result.value.reachedEnd) return AppResult.Ok(following)
                    after = result.value.next
                }
            }
        }
        return AppResult.Ok(following)
    }

    /**
     * 書き込みの結果 [result] を仕上げる。失敗のうち、読んでから書くまでの間に別の端末が先に書いたときに返りうる種類
     * （権限の拒否・原因不明）だけは、サーバーから 1 回読み直す。もう望む状態 [desired] になっていれば「何も書かなかった」成功とし、
     * 記録しない。違うか、読み直しも失敗したら、元の失敗を記録して返す。
     */
    private suspend fun settle(
        result: AppResult<FollowWrite>,
        ref: DocRef,
        desired: Boolean,
        context: String,
    ): AppResult<FollowWrite> {
        if (result !is AppResult.Err) return result
        val mayHaveBeenOvertaken = result.error is AppError.PermissionDenied || result.error is AppError.Unknown
        if (mayHaveBeenOvertaken && exists(ref) == AppResult.Ok(desired)) return AppResult.Ok(FollowWrite.UNCHANGED)
        analytics.recordForwardedWriteFailure(result.error, context)
        return result
    }

    /** [ref] の文書がサーバーにあるか。 */
    private suspend fun exists(ref: DocRef): AppResult<Boolean> =
        when (val result = reader.get(ref, ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(result.value != null)
        }

    /** ログインしていないときの書き込みは誤りなので、入口の「未ログイン」の断りと同じ扱いで記録して返す。 */
    private fun refuseNotSignedIn(context: String): AppResult.Err {
        analytics.logError(AppError.PermissionDenied, context)
        return AppResult.Err(AppError.PermissionDenied)
    }

    private companion object {
        /** 記録の発生箇所（`クラス名.メソッド名`）。 */
        const val FOLLOW_CONTEXT = "FollowRepository.follow"
        const val UNFOLLOW_CONTEXT = "FollowRepository.unfollow"
        const val REMOVE_FOLLOWER_CONTEXT = "FollowRepository.removeFollower"
    }
}

/** フォロー文書を飛ばした理由：2 つの uid のどちらかが無いか、文字列でない。 */
internal const val REASON_MISSING_FOLLOW_UID = "missingFollowUid"

/** フォロー文書を飛ばした理由：2 つの uid のどちらかが、文書の ID に使えない値（空など）。 */
internal const val REASON_UNUSABLE_FOLLOW_UID = "unusableFollowUid"

/**
 * クエリの結果 [raw] を一覧の 1 ページにする。壊れた 1 件は [reportUnreadable] に種類と理由だけを渡して飛ばす。
 * 続きの有無と起点は、変換の前に届いた文書で決める（変換できた行の数で決めると、壊れた 1 件があるだけで続きを読まなくなる）。
 */
internal fun followPageOf(
    kind: FollowListKind,
    raw: RawPage,
    reportUnreadable: (kind: FollowListKind, reason: String) -> Unit,
): FollowPage = FollowPage(
    rows = raw.documents.mapNotNull { document -> followRowOf(kind, document) { reportUnreadable(kind, it) } },
    next = raw.cursor,
    reachedEnd = raw.documents.size < QuerySpec.Follows.PAGE_SIZE,
)

/** フォロー文書 1 件を行にする。読めなければ理由を [onSkipped] に渡して null を返す。 */
private fun followRowOf(kind: FollowListKind, document: RawDocument, onSkipped: (reason: String) -> Unit): FollowRow? {
    val followerId = document.data["followerId"] as? String
    val followeeId = document.data["followeeId"] as? String
    if (followerId == null || followeeId == null) {
        onSkipped(REASON_MISSING_FOLLOW_UID)
        return null
    }
    if (!DocRef.isUsableId(followerId) || !DocRef.isUsableId(followeeId)) {
        onSkipped(REASON_UNUSABLE_FOLLOW_UID)
        return null
    }
    val shown = when (kind) {
        FollowListKind.FOLLOWERS -> followerId
        FollowListKind.FOLLOWING -> followeeId
    }
    return FollowRow(followId = document.id, uid = Uid(shown))
}
