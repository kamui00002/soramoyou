// ⭐️ お気に入りの読み書き：保存と解除・保存済みかの確認・一覧の 1 ページ・投稿 1 件ずつ・見せる設定（android-favorites 要件 1〜4・6・7）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.contract.document.DocumentBuilders
import com.yoshidometoru.soramoyou.contract.document.ShapeContracts
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.time.Clock
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/**
 * お気に入りの一覧の 1 ページ（投稿はまだ読んでいない）。
 *
 * @property postIds 保存した投稿の ID。保存した日時の新しい順。
 * @property brokenCount 投稿の ID を読めずに飛ばした文書の数。
 * @property next 続きの起点（届いた最後の 1 件）。
 * @property reachedEnd 続きが無いか。飛ばした文書も含めて、届いた数で決める。
 */
data class FavoritesPage(val postIds: List<PostId>, val brokenCount: Int, val next: RawCursor?, val reachedEnd: Boolean)

/**
 * 保存済みかの確認の結果。
 *
 * @property saved 読めた投稿だけの「保存済みか」。読めなかった投稿は入れない（未保存とは限らないため）。
 * @property error 1 件でも読めなかったときの、最初の失敗。
 */
data class FavoriteCheck(val saved: Map<PostId, Boolean>, val error: AppError?)

/** 保存した投稿を 1 件読んだ結果。 */
sealed interface FavoritePostRead {
    data class Shown(val post: PostView) : FavoritePostRead

    /** 削除された・見る権限が無い・表示できる形でない。理由は持たない。[author] は、文書を読めて投稿者が分かるときだけ入る。 */
    data class Unavailable(val author: Uid?) : FavoritePostRead

    /** 通信などの一時的な失敗。表示できない投稿とは分ける（混ぜると、空が黙って減る）。 */
    data class Failed(val error: AppError) : FavoritePostRead
}

/**
 * お気に入りの読み書き。状態は持たない（[FavoriteStateStore] が持つ）。
 *
 * 読み取りは全てサーバーから行う（圏外で、端末に残った分を成功として扱わないため）。読み取りの失敗は記録せず、呼んだ側が記録する。
 * 書き込みの失敗は、この部品が記録する。ログインしていなければ、どれも `PermissionDenied`。
 */
interface FavoriteRepository {

    /**
     * [postId] を、望む状態 [desired]（true＝保存済み）にそろえる。すでに望む状態なら何も書かずに成功とし、保存した日時を変えない。
     * オフラインと分かっているときは送らずに `Network` を返す。
     */
    suspend fun setFavorite(postId: PostId, desired: Boolean): AppResult<Unit>

    /** [postIds] が保存済みかを、投稿ごとに確かめる。一部を読めなくても、読めた分は返す。 */
    suspend fun check(postIds: List<PostId>): FavoriteCheck

    /** 保存した投稿の ID を [after] の続きから 1 ページ読む。壊れた文書は、その 1 件だけを飛ばす。 */
    suspend fun page(after: RawCursor?): AppResult<FavoritesPage>

    /** [postIds] の投稿を同時に読み、渡した順で返す。 */
    suspend fun posts(postIds: List<PostId>): List<FavoritePostRead>

    /** お気に入りをフォロワーに見せる設定か。値が真偽値の true のときだけ true。 */
    suspend fun showsFavorites(): AppResult<Boolean>
}

/**
 * [FavoriteRepository] の実装。書き込みは必ず [gateway]、読み取りは [reader] を通す。
 *
 * @param isOnline 押した時点で接続があるか。無いと分かっているときだけ送らない。
 * @param reportUnreadable 飛ばしたお気に入りの文書の、理由の定数だけを残す口（本番は Logcat の警告）。uid と投稿の ID は渡さない。
 * @param clock 端末の時刻。1 回の書き込みで 1 度だけ読む。
 */
class DefaultFavoriteRepository(
    private val gateway: FirestoreWriteGateway,
    private val reader: FirestoreReader,
    private val postReader: PostDocumentReader,
    private val analytics: AnalyticsFacade,
    private val currentUid: () -> Uid?,
    private val isOnline: () -> Boolean,
    private val reportUnreadable: (reason: String) -> Unit,
    private val clock: Clock = Clock.systemUTC(),
) : FavoriteRepository {

    override suspend fun setFavorite(postId: PostId, desired: Boolean): AppResult<Unit> {
        val uid = currentUid() ?: return refuse(AppError.PermissionDenied)
        // 時刻はトランザクションの外で 1 回だけ読む（中身は SDK にやり直されることがあり、やり直すたびに値が変わらないように）
        val now = Instant.now(clock)
        // つながっていないと分かっているときは送らない。トランザクションは圏外では失敗し、それまで待たせるだけになる
        if (!isOnline()) return refuse(AppError.Network)
        val ref = DocRef.favorite(uid, postId.value)

        val result = gateway.transaction(WriteCapability.FAVORITE) {
            val saved = get(ref) != null
            when {
                desired && !saved -> create(ref, ShapeContracts.FAVORITE_CREATE, DocumentBuilders.favoriteCreate(postId, now))
                !desired && saved -> delete(ref)
                // 既に望む状態：何も書かない（保存した日時も変わらない）
                else -> Unit
            }
        }
        if (result !is AppResult.Err) return result
        // 別の端末に先を越されたときに返りうる失敗だけは、1 回読み直す。もう望む状態なら成功とする。
        // 権限の拒否は読み直さない：入口が退会中と未ログインを断るときにも返るので、その断りを成功に変えてしまう（フォローの settle と違う点）
        val mayHaveBeenOvertaken = result.error is AppError.NotFound || result.error is AppError.Unknown
        if (mayHaveBeenOvertaken && isSaved(ref) == AppResult.Ok(desired)) return AppResult.Ok(Unit)
        analytics.recordForwardedWriteFailure(result.error, SET_FAVORITE_CONTEXT)
        return result
    }

    override suspend fun check(postIds: List<PostId>): FavoriteCheck {
        val uid = currentUid() ?: return FavoriteCheck(emptyMap(), AppError.PermissionDenied)
        val reads = coroutineScope {
            postIds.distinct().map { postId -> async { postId to isSaved(DocRef.favorite(uid, postId.value)) } }.awaitAll()
        }
        return FavoriteCheck(
            saved = buildMap { reads.forEach { (postId, read) -> if (read is AppResult.Ok) put(postId, read.value) } },
            error = reads.firstNotNullOfOrNull { (_, read) -> (read as? AppResult.Err)?.error },
        )
    }

    override suspend fun page(after: RawCursor?): AppResult<FavoritesPage> {
        val uid = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        return when (val result = reader.query(QuerySpec.Favorites(uid, after), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> {
                val documents = result.value.documents
                val postIds = documents.mapNotNull(::postIdOf)
                AppResult.Ok(
                    FavoritesPage(
                        postIds = postIds,
                        brokenCount = documents.size - postIds.size,
                        next = result.value.cursor,
                        reachedEnd = documents.size < QuerySpec.Favorites.PAGE_SIZE,
                    ),
                )
            }
        }
    }

    override suspend fun posts(postIds: List<PostId>): List<FavoritePostRead> = coroutineScope {
        postIds.map { postId -> async { readPost(postId) } }.awaitAll()
    }

    override suspend fun showsFavorites(): AppResult<Boolean> {
        val uid = currentUid() ?: return AppResult.Err(AppError.PermissionDenied)
        return when (val result = reader.get(DocRef.publicProfile(uid), ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(result.value?.data?.get(FIELD_SHOWS_FAVORITES) == true)
        }
    }

    private suspend fun readPost(postId: PostId): FavoritePostRead =
        when (val result = reader.get(DocRef.post(postId), ReadSource.SERVER)) {
            is AppResult.Err -> when (result.error) {
                // 削除済みの投稿も、多くは権限の拒否として返る
                is AppError.PermissionDenied, is AppError.NotFound -> FavoritePostRead.Unavailable(author = null)
                else -> FavoritePostRead.Failed(result.error)
            }
            is AppResult.Ok -> result.value?.let(::readDocument) ?: FavoritePostRead.Unavailable(author = null)
        }

    private fun readDocument(document: RawDocument): FavoritePostRead =
        when (val outcome = postReader.read(document)) {
            is ReadOutcome.Ok -> FavoritePostRead.Shown(outcome.post)
            is ReadOutcome.Skipped -> FavoritePostRead.Unavailable((document.data["userId"] as? String)?.takeIf { it.isNotEmpty() }?.let(::Uid))
        }

    /** お気に入りの文書が指す投稿の ID。無い・文字列でない・ID に使えない値なら、理由だけを残して null。 */
    private fun postIdOf(document: RawDocument): PostId? {
        val value = document.data["postId"] as? String
        val reason = when {
            value == null -> REASON_MISSING_FAVORITE_POST_ID
            !DocRef.isUsableId(value) -> REASON_UNUSABLE_FAVORITE_POST_ID
            else -> return PostId(value)
        }
        reportUnreadable(reason)
        return null
    }

    /** [ref] の文書がサーバーにあるか。 */
    private suspend fun isSaved(ref: DocRef): AppResult<Boolean> =
        when (val result = reader.get(ref, ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(result.value != null)
        }

    /** 入口に渡す前に断った書き込みを記録して返す。 */
    private fun refuse(error: AppError): AppResult.Err {
        analytics.logError(error, SET_FAVORITE_CONTEXT)
        return AppResult.Err(error)
    }

    internal companion object {
        /** 記録の発生箇所（`クラス名.メソッド名`）。 */
        const val SET_FAVORITE_CONTEXT = "FavoriteRepository.setFavorite"

        /** お気に入りをフォロワーに見せる設定の項目名（iOS の ProfileSectionVisibility と rules が同じ名前を見る）。 */
        const val FIELD_SHOWS_FAVORITES = "showsFavorites"
    }
}

/** お気に入りの文書を飛ばした理由：投稿の ID が無いか、文字列でない。 */
internal const val REASON_MISSING_FAVORITE_POST_ID = "missingFavoritePostId"

/** お気に入りの文書を飛ばした理由：投稿の ID が、文書の ID に使えない値（空など）。 */
internal const val REASON_UNUSABLE_FAVORITE_POST_ID = "unusableFavoritePostId"
