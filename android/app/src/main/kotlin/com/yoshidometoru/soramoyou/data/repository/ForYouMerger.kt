// ⭐️ 「あなた向け」の投稿を、いくつもの問い合わせから新しい順に混ぜる部品（android-for-you 要件 3・5・6）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/** 混ぜる元の 1 本の問い合わせ。公開の条件は QuerySpec の側にあり、ここからは外せない。 */
internal sealed interface ForYouStream {
    /** この人たち（1〜30 人）の公開投稿。 */
    data class People(val uids: List<Uid>) : ForYouStream

    /** このタグのどれか（1〜30 個）が付いた公開投稿。 */
    data class Tags(val tags: List<String>) : ForYouStream
}

/** 混ぜる投稿。並べるのに要る作成日時が必ずある（日時を読めない投稿は、ページにする時に飛ばす）。 */
internal data class ForYouPost(val post: PostView, val createdAt: Instant)

/**
 * 1 本の 1 ページ。
 *
 * @property next 続きの起点（変換前の最後の 1 件）。
 * @property exhausted 続きが無いか。読めた投稿の数でなく、届いた文書の数で決める。
 */
internal data class ForYouPage(val posts: List<ForYouPost>, val next: RawCursor?, val exhausted: Boolean)

/**
 * 1 本の進み具合。
 *
 * @property buffer 読んだが、まだ出していない投稿（新しい順）。
 * @property next この 1 本の続きの起点。
 * @property dropped 先頭からの読み込みで失敗したので外した。先頭から読み直すまで使わない。
 */
internal data class StreamState(
    val stream: ForYouStream,
    val buffer: List<ForYouPost> = emptyList(),
    val next: RawCursor? = null,
    val exhausted: Boolean = false,
    val dropped: Boolean = false,
) {
    /** 手元が空で、続きがある。この本にもっと新しい投稿が残りうるので、先に読まないと何も出せない。 */
    val needsPage: Boolean get() = !dropped && !exhausted && buffer.isEmpty()
}

/**
 * 続きの起点。変えない値なので、失敗したときに前の値へ戻れる。
 *
 * @property seen もう出した投稿と、ブロックで捨てた投稿。ページをまたぐ重なりを除くのに使う。
 */
internal data class ForYouCursor(val streams: List<StreamState>, val seen: Set<PostId> = emptySet()) {
    /** どの本にも、もう出すものが無い。 */
    val ended: Boolean get() = streams.all { it.dropped || (it.exhausted && it.buffer.isEmpty()) }

    companion object {
        /** [streams] を先頭から読む起点。 */
        fun startOf(streams: List<ForYouStream>): ForYouCursor = ForYouCursor(streams.map { StreamState(it) })
    }
}

/** 先頭からの読み込みか、続きか。失敗の扱いが違う（[ForYouMerger.advance]）。 */
internal enum class MergeMode { HEAD, MORE }

internal sealed interface MergeResult {
    /**
     * 進めた。
     *
     * @property failures この回で外した本の失敗。
     * @property anyPageRead 1 ページでも読めた本があるか。
     */
    data class Advanced(
        val posts: List<PostView>,
        val cursor: ForYouCursor,
        val failures: List<AppError>,
        val anyPageRead: Boolean,
    ) : MergeResult

    /** 続きの失敗。新しい起点を持たないので、呼ぶ側は前の起点のままになり、同じ位置から読み直せる。 */
    data class Failed(val errors: List<AppError>) : MergeResult
}

/**
 * いくつもの本を、作成日時の新しい順に 1 つの並びへ混ぜる。Firestore を知らず、状態も持たない。
 *
 * iOS の MergedFeedPaginator と違う点：
 * - 続きの失敗を覚え込まない。その回をまるごと捨て、前の起点から読み直せるようにする
 * - 同じ日時の投稿は ID の大きい順。1 本の中のサーバーの順と同じ向きなので、本の分け方が変わっても並びが変わらない
 * - 1 回に 1 本を続けて読む回数に上限がある
 *
 * @param pageSize 1 回に出す件数の上限。
 */
internal class ForYouMerger(
    private val pageSize: Int = PAGE_SIZE,
    private val fetch: suspend (stream: ForYouStream, after: RawCursor?) -> AppResult<ForYouPage>,
) {

    /**
     * [start] から最大 [pageSize] 件を取り出す。[start] は変えない。
     *
     * 失敗したとき：[MergeMode.HEAD] はその本だけを外して続け、[MergeMode.MORE] はこの回を捨てて [MergeResult.Failed] を返す。
     * 上限（[MAX_PAGES_PER_STREAM]）で止まったときは、出せた分だけを返し、続きあり（`ended` が false）のままにする。
     *
     * @param isBlocked 出さない人か。1 件ごとに聞くので、読んでいる途中のブロックも効く。
     */
    suspend fun advance(start: ForYouCursor, mode: MergeMode, isBlocked: (Uid) -> Boolean): MergeResult {
        val streams = start.streams.toMutableList()
        val seen = start.seen.toMutableSet()
        val out = mutableListOf<PostView>()
        val failures = mutableListOf<AppError>()
        val pagesRead = IntArray(streams.size)
        var anyPageRead = false

        while (out.size < pageSize) {
            val need = streams.indices.filter { streams[it].needsPage }
            if (need.isNotEmpty()) {
                if (need.any { pagesRead[it] >= MAX_PAGES_PER_STREAM }) break
                val results = fetchAll(need.map { streams[it] })
                val errors = results.filterIsInstance<AppResult.Err>().map { it.error }
                if (mode == MergeMode.MORE && errors.isNotEmpty()) return MergeResult.Failed(errors)
                failures += errors
                need.zip(results).forEach { (index, result) ->
                    val state = streams[index]
                    when (result) {
                        is AppResult.Err -> streams[index] = state.copy(dropped = true)
                        is AppResult.Ok -> {
                            val page = result.value
                            streams[index] = state.copy(buffer = page.posts, next = page.next, exhausted = page.exhausted)
                            pagesRead[index]++
                            anyPageRead = true
                        }
                    }
                }
                // 読めない投稿だけのページだった本があれば、もう一度読む。その間は、ほかの本を先に出さない
                continue
            }
            val newest = streams.indices.filter { streams[it].buffer.isNotEmpty() }
                .maxWithOrNull(compareBy(NEWEST_LAST) { streams[it].buffer.first() })
                ?: break
            val state = streams[newest]
            val best = state.buffer.first().post
            streams[newest] = state.copy(buffer = state.buffer.drop(1))
            if (seen.add(best.postId) && !isBlocked(best.userId)) out += best
        }
        return MergeResult.Advanced(out, ForYouCursor(streams, seen), failures, anyPageRead)
    }

    /** [states] の次のページを、並べて読む。 */
    private suspend fun fetchAll(states: List<StreamState>): List<AppResult<ForYouPage>> = coroutineScope {
        states.map { async { fetch(it.stream, it.next) } }.awaitAll()
    }

    companion object {
        /** 1 回に出す件数（iOS と同じ 20 件）。 */
        const val PAGE_SIZE: Int = 20

        /** 1 回の読み込みで、同じ本を続けて読むページ数の上限。 */
        const val MAX_PAGES_PER_STREAM: Int = 4

        /** 新しい投稿ほど後ろ。同じ日時なら ID の大きい方が後ろ。 */
        private val NEWEST_LAST: Comparator<ForYouPost> = compareBy({ it.createdAt }, { it.post.postId.value })
    }
}
