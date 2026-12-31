// ⭐️ 「あなた向け」の読み始め（ブロック・フォロー中の人・タグ）と、1 本の 1 ページの読み取り（android-for-you 要件 3・6・7）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/** タグの出所。フォロー中・自分の投稿からの補い・タグなし。 */
internal enum class ForYouTagSource { FOLLOWED, INFERRED, NONE }

/** 「あなた向け」に使うタグと、その出所。 */
internal data class ForYouTags(val tags: List<String>, val source: ForYouTagSource)

/**
 * 読み始めに要る 3 つ。1 つずつ失敗しうるので、別々の結果で持つ。
 *
 * @property blocked ブロック中の人。
 * @property followees フォロー中の人（新しい順に最大 [ForYouRepository.MAX_FOLLOWEES] 人）。
 * @property tags 使うタグ。[blocked] も失敗しているなら同じ 1 回の読み取りの失敗、[blocked] が成功しているなら補いのタグの失敗。
 */
internal data class ForYouSetup(
    val blocked: AppResult<Set<Uid>>,
    val followees: AppResult<List<Uid>>,
    val tags: AppResult<ForYouTags>,
)

/** 「あなた向け」の読み取り。状態を持たず、失敗を記録しない（記録は呼ぶ側）。全部サーバーから読む。 */
internal interface ForYouRepository {

    /** [me] の読み始めの 3 つを読む。 */
    suspend fun prepare(me: Uid): ForYouSetup

    /** [stream] の [after] の続きを 1 ページ読む。読めない投稿は、その 1 件だけを飛ばす。 */
    suspend fun page(stream: ForYouStream, after: RawCursor?): AppResult<ForYouPage>

    companion object {
        /** フォロー中の人を使う上限（iOS と同じ 100 人）。 */
        const val MAX_FOLLOWEES: Int = 100

        /** フォロー中のタグを使う上限（iOS と同じ 30 個。1 本の問い合わせに並べられる上限でもある）。 */
        const val MAX_FOLLOWED_TAGS: Int = 30
    }
}

/** フォロー中の人とタグから、混ぜる本を作る。人は 30 人ずつに分け、タグは 1 本。どちらも無ければ 0 本。 */
internal fun forYouStreamsOf(followees: List<Uid>, tags: List<String>): List<ForYouStream> = buildList {
    followees.chunked(QuerySpec.MAX_ANY_OF).mapTo(this) { ForYouStream.People(it) }
    if (tags.isNotEmpty()) add(ForYouStream.Tags(tags))
}

/**
 * [ForYouRepository] の実装。
 *
 * ブロックの一覧に BlockListRepository を使わないのは、取得元を指定せずに読むため（通信が無いと、端末に残った分を成功として受け取りうる）。
 * ブロックとタグは同じ文書にあるので、ここで 1 回だけサーバーから読む。
 *
 * @param reportUnreadable 読めずに飛ばした投稿の道と理由を、端末のログに残す口（分析には送らない）。
 */
internal class DefaultForYouRepository(
    private val reader: FirestoreReader,
    private val follows: FollowRepository,
    private val postReader: PostDocumentReader,
    private val reportUnreadable: (path: String, reason: String) -> Unit,
) : ForYouRepository {

    override suspend fun prepare(me: Uid): ForYouSetup = coroutineScope {
        val followees = async { followeesOf(me) }
        val user = reader.get(DocRef.user(me), ReadSource.SERVER)
        val tags = when (user) {
            is AppResult.Err -> user
            is AppResult.Ok -> tagsOf(me, user.value)
        }
        val blocked = when (user) {
            is AppResult.Err -> user
            is AppResult.Ok -> AppResult.Ok(stringsIn(user.value, DefaultBlockListRepository.FIELD_BLOCKED_USER_IDS).mapTo(mutableSetOf(), ::Uid))
        }
        ForYouSetup(blocked, followees.await(), tags)
    }

    override suspend fun page(stream: ForYouStream, after: RawCursor?): AppResult<ForYouPage> {
        val (spec, size) = when (stream) {
            is ForYouStream.People -> QuerySpec.PublicPostsByUsers(stream.uids, after) to QuerySpec.PublicPostsByUsers.PAGE_SIZE
            is ForYouStream.Tags -> QuerySpec.PublicPostsByTags(stream.tags, after) to QuerySpec.PublicPostsByTags.PAGE_SIZE
        }
        return when (val result = reader.query(spec, ReadSource.SERVER)) {
            is AppResult.Err -> result
            is AppResult.Ok -> AppResult.Ok(
                ForYouPage(
                    posts = result.value.documents.mapNotNull(::forYouPostOf),
                    next = result.value.cursor,
                    exhausted = result.value.documents.size < size,
                ),
            )
        }
    }

    /** フォロー中の人を、上限に達するか続きが無くなるまで読む。1 ページでも読めなければ全体を失敗にする（一部だけで続けない）。 */
    private suspend fun followeesOf(me: Uid): AppResult<List<Uid>> {
        val found = linkedSetOf<Uid>()
        var after: RawCursor? = null
        while (found.size < ForYouRepository.MAX_FOLLOWEES) {
            when (val result = follows.page(FollowListKind.FOLLOWING, me, after)) {
                is AppResult.Err -> return result
                is AppResult.Ok -> {
                    result.value.rows.mapTo(found) { it.uid }
                    if (result.value.reachedEnd) break
                    after = result.value.next
                }
            }
        }
        return AppResult.Ok(found.take(ForYouRepository.MAX_FOLLOWEES))
    }

    /** フォロー中のタグ。1 つも無いときだけ、自分の投稿を 1 ページ読んで補う。 */
    private suspend fun tagsOf(me: Uid, user: RawDocument?): AppResult<ForYouTags> {
        val followed = stringsIn(user, FIELD_FOLLOWED_TAGS).take(ForYouRepository.MAX_FOLLOWED_TAGS)
        if (followed.isNotEmpty()) return AppResult.Ok(ForYouTags(followed, ForYouTagSource.FOLLOWED))
        return when (val own = reader.query(QuerySpec.OwnPosts(me, after = null), ReadSource.SERVER)) {
            is AppResult.Err -> own
            is AppResult.Ok -> {
                val inferred = rankForYouTags(own.value.documents)
                AppResult.Ok(ForYouTags(inferred, if (inferred.isEmpty()) ForYouTagSource.NONE else ForYouTagSource.INFERRED))
            }
        }
    }

    /** 投稿の文書を混ぜる投稿にする。表示できないか、作成日時を読めなければ null（並べる所が決まらないため）。 */
    private fun forYouPostOf(document: RawDocument): ForYouPost? =
        when (val outcome = postReader.read(document)) {
            is ReadOutcome.Skipped -> {
                reportUnreadable(outcome.path, outcome.reason)
                null
            }
            is ReadOutcome.Ok -> {
                val createdAt = outcome.post.createdAt
                if (createdAt == null) reportUnreadable(DocRef.post(PostId(document.id)).path, REASON_MISSING_CREATED_AT)
                createdAt?.let { ForYouPost(outcome.post, it) }
            }
        }

    /** [document] の [field] の配列のうち、文字列の要素だけ。文書が無い・配列でないなら空。文字は変えない。 */
    private fun stringsIn(document: RawDocument?, field: String): List<String> =
        (document?.data?.get(field) as? List<*>)?.filterIsInstance<String>().orEmpty()

    internal companion object {
        /** フォロー中のタグの配列の項目名。 */
        const val FIELD_FOLLOWED_TAGS = "followedTags"

        /** 投稿を飛ばした理由：作成日時が無いか、日時でない。 */
        const val REASON_MISSING_CREATED_AT = "missingCreatedAt"
    }
}
