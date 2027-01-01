// ⭐️ 「あなた向け」の混ぜ方の単体テスト（android-for-you 要件 3・5・6・10.9。前半の期待値は iOS の MergedFeedPaginatorTests を写した）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.feature.feed.post
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

class ForYouMergerTest {

    private val people = ForYouStream.People(listOf(Uid("alice")))
    private val tags = ForYouStream.Tags(listOf("空"))
    private val third = ForYouStream.People(listOf(Uid("carol")))

    /** 本ごとのページの列。続きの起点はページの番号で、最後のページだけが「続きなし」。 */
    private val pages = mutableMapOf<ForYouStream, List<ForYouPage>>()

    /** 読んだ本と、読んだページの番号。 */
    private val fetched = mutableListOf<Pair<ForYouStream, Int>>()

    /** 次に読まれたら 1 回だけ失敗させる（本とページの番号）。 */
    private val failing = mutableMapOf<Pair<ForYouStream, Int>, AppError>()

    private fun item(id: String, at: Long, author: String = "u-$id") = ForYouPost(post(id, author), Instant.ofEpochSecond(at))

    /** [stream] のページを決める。[more] なら、最後のページの後にも続きがあるとする。 */
    private fun give(stream: ForYouStream, vararg contents: List<ForYouPost>, more: Boolean = false) {
        pages[stream] = contents.mapIndexed { index, posts ->
            ForYouPage(posts, next = RawCursor(index + 1), exhausted = !more && index == contents.lastIndex)
        }
    }

    private fun merger(pageSize: Int = 20) = ForYouMerger(pageSize) { stream, after ->
        val index = after?.token as Int? ?: 0
        fetched += stream to index
        failing.remove(stream to index)?.let { AppResult.Err(it) } ?: AppResult.Ok(pages.getValue(stream)[index])
    }

    private fun start(vararg streams: ForYouStream) = ForYouCursor.startOf(streams.toList())

    private fun ForYouMerger.run(
        cursor: ForYouCursor,
        mode: MergeMode = MergeMode.HEAD,
        blocked: Set<String> = emptySet(),
    ): MergeResult = runBlocking { advance(cursor, mode) { it.value in blocked } }

    private fun ForYouMerger.advanced(
        cursor: ForYouCursor,
        mode: MergeMode = MergeMode.HEAD,
        blocked: Set<String> = emptySet(),
    ): MergeResult.Advanced = assertIs<MergeResult.Advanced>(run(cursor, mode, blocked))

    private val MergeResult.Advanced.ids get() = posts.map { it.postId.value }

    // ── iOS の試験から写した期待値 ──

    @Test
    fun `2本を新しい順に混ぜる`() {
        give(people, listOf(item("a1", 100), item("a2", 80), item("a3", 60)))
        give(tags, listOf(item("b1", 90), item("b2", 70), item("b3", 50)))

        val result = merger().advanced(start(people, tags))

        assertEquals(listOf("a1", "b1", "a2", "b2", "a3", "b3"), result.ids)
        assertTrue(result.cursor.ended)
    }

    @Test
    fun `ページの境目でも順が逆にならない`() {
        give(people, listOf(item("a1", 100), item("a2", 90)), listOf(item("a3", 20), item("a4", 10)))
        give(tags, listOf(item("b1", 95), item("b2", 30), item("b3", 25)))
        val merger = merger(pageSize = 3)

        val ids = mutableListOf<String>()
        var cursor = start(people, tags)
        var mode = MergeMode.HEAD
        while (!cursor.ended) {
            val result = merger.advanced(cursor, mode)
            ids += result.ids
            cursor = result.cursor
            mode = MergeMode.MORE
        }

        assertEquals(listOf("a1", "b1", "a2", "b2", "b3", "a3", "a4"), ids)
    }

    @Test
    fun `両方に出る投稿は1回だけ出す`() {
        give(people, listOf(item("x", 100), item("a", 80)))
        give(tags, listOf(item("x", 100), item("b", 90)))

        assertEquals(listOf("x", "b", "a"), merger().advanced(start(people, tags)).ids)
    }

    @Test
    fun `片方が尽きても、もう片方が残っていれば続きがある`() {
        give(people, listOf(item("a1", 100)))
        give(tags, listOf(item("b1", 90), item("b2", 80), item("b3", 70), item("b4", 60), item("b5", 50)))
        val merger = merger(pageSize = 3)

        val first = merger.advanced(start(people, tags))
        assertEquals(listOf("a1", "b1", "b2"), first.ids)
        assertFalse(first.cursor.ended)

        val second = merger.advanced(first.cursor, MergeMode.MORE)
        assertEquals(listOf("b3", "b4", "b5"), second.ids)
        assertTrue(second.cursor.ended)
    }

    @Test
    fun `先頭で1本だけ失敗したら、その本を外して残りを出す`() {
        failing[people to 0] = AppError.PermissionDenied
        give(tags, listOf(item("b1", 90)))

        val result = merger().advanced(start(people, tags))

        assertEquals(listOf("b1"), result.ids)
        assertEquals(listOf<AppError>(AppError.PermissionDenied), result.failures)
        assertTrue(result.anyPageRead)
        assertTrue(result.cursor.ended)
    }

    @Test
    fun `先頭で全部失敗したら、1ページも読めなかったと分かる`() {
        failing[people to 0] = AppError.Network
        failing[tags to 0] = AppError.PermissionDenied

        val result = merger().advanced(start(people, tags))

        assertEquals(emptyList(), result.ids)
        assertEquals(listOf(AppError.Network, AppError.PermissionDenied), result.failures)
        assertFalse(result.anyPageRead)
    }

    @Test
    fun `同じ日時の投稿は、IDの大きい順に出す`() {
        // iOS は小さい順。1 本の中のサーバーの順と向きをそろえるため、逆にしてある
        give(people, listOf(item("mmm", 100)))
        give(tags, listOf(item("zzz", 100)))
        give(third, listOf(item("aaa", 100)))

        assertEquals(listOf("zzz", "mmm", "aaa"), merger().advanced(start(people, tags, third)).ids)
        assertEquals(listOf("zzz", "mmm", "aaa"), merger().advanced(start(third, people, tags)).ids)
    }

    @Test
    fun `0本なら、何も読まずに最初から続きなし`() {
        assertTrue(start().ended)
        val result = merger().advanced(start())
        assertEquals(emptyList(), result.ids)
        assertTrue(result.cursor.ended)
        assertEquals(emptyList(), fetched)
    }

    @Test
    fun `読めない投稿だけのページの後も、続きを読む`() {
        give(people, emptyList(), listOf(item("a1", 100)))

        assertEquals(listOf("a1"), merger().advanced(start(people)).ids)
        assertEquals(listOf<Pair<ForYouStream, Int>>(people to 0, people to 1), fetched)
    }

    @Test
    fun `読めない投稿だけのページの間は、ほかの本を先に出さない`() {
        give(people, emptyList(), listOf(item("a1", 100)))
        give(tags, listOf(item("b1", 50)))

        assertEquals(listOf("a1", "b1"), merger().advanced(start(people, tags)).ids)
    }

    @Test
    fun `空のページばかりで進まない本があっても、4ページで止まる`() {
        give(people, emptyList(), emptyList(), emptyList(), emptyList(), emptyList(), more = true)
        give(tags, listOf(item("b1", 50)))

        val result = merger().advanced(start(people, tags))

        assertEquals(emptyList(), result.ids)
        assertEquals(4, fetched.count { it.first == people })
        assertFalse(result.cursor.ended)
    }

    // ── Android で足した決まり ──

    @Test
    fun `4ページの上限で止まった続きから、抜けも重なりも無く進む`() {
        // 1 ページに 1 件だけの本を、20 件に届くまで読み続けると 5 ページ目が要る
        give(people, *Array(6) { listOf(item("a$it", 100L - it)) })
        val merger = merger()

        val first = merger.advanced(start(people))
        assertEquals(listOf("a0", "a1", "a2", "a3"), first.ids)
        assertFalse(first.cursor.ended)

        val second = merger.advanced(first.cursor, MergeMode.MORE)
        assertEquals(listOf("a4", "a5"), second.ids)
        assertTrue(second.cursor.ended)
        assertEquals(List(6) { people to it }, fetched.toList<Pair<ForYouStream, Int>>())
    }

    @Test
    fun `上限で止まるとき、ほかの本の手元の投稿は捨てずに次へ残す`() {
        give(people, *Array(5) { listOf(item("a$it", 100L - it)) })
        give(tags, listOf(item("b1", 50)))
        val merger = merger()

        val first = merger.advanced(start(people, tags))
        val second = merger.advanced(first.cursor, MergeMode.MORE)

        assertEquals(listOf("a0", "a1", "a2", "a3"), first.ids)
        assertEquals(listOf("a4", "b1"), second.ids)
        assertEquals(1, fetched.count { it.first == tags }, "手元が残っている本は読み直さない")
    }

    @Test
    fun `続きの失敗では新しい起点を返さず、同じ起点から読み直すと抜けも重なりも無い`() {
        give(people, listOf(item("a1", 100)), listOf(item("a2", 80)))
        give(tags, listOf(item("b1", 90)), listOf(item("b2", 70)))
        val merger = merger(pageSize = 1)
        val first = merger.advanced(start(people, tags))
        assertEquals(listOf("a1"), first.ids)

        // a の 2 ページ目は読めて、b の 2 ページ目だけが失敗する回
        val wide = merger()
        failing[tags to 1] = AppError.Network
        val failed = wide.run(first.cursor, MergeMode.MORE)
        assertEquals(MergeResult.Failed(listOf(AppError.Network)), failed)

        val retried = wide.advanced(first.cursor, MergeMode.MORE)
        assertEquals(listOf("b1", "a2", "b2"), retried.ids)
        assertTrue(retried.cursor.ended)
    }

    @Test
    fun `先頭で外した本は、続きで読み直さない`() {
        failing[people to 0] = AppError.Network
        give(tags, listOf(item("b1", 90)), listOf(item("b2", 80)))
        val merger = merger(pageSize = 1)

        val first = merger.advanced(start(people, tags))
        val second = merger.advanced(first.cursor, MergeMode.MORE)

        assertEquals(listOf("b2"), second.ids)
        assertEquals(1, fetched.count { it.first == people })
    }

    @Test
    fun `先頭の2ページ目で失敗した本は外し、1ページ目の投稿は残す`() {
        give(people, listOf(item("a1", 100)), listOf(item("a2", 90)))
        failing[people to 1] = AppError.Network

        val result = merger().advanced(start(people))

        assertEquals(listOf("a1"), result.ids)
        assertTrue(result.anyPageRead)
        assertEquals(listOf<AppError>(AppError.Network), result.failures)
    }

    @Test
    fun `ページをまたいで重なる投稿も、1回だけ出す`() {
        // 同じ投稿が、片方では 1 回目に、もう片方では 2 回目に出てくる
        give(people, listOf(item("x", 100)))
        give(tags, listOf(item("x", 100), item("b", 50)))
        val merger = merger(pageSize = 1)

        val first = merger.advanced(start(people, tags))
        val second = merger.advanced(first.cursor, MergeMode.MORE)

        assertEquals(listOf("x"), first.ids)
        assertEquals(listOf("b"), second.ids)
    }

    @Test
    fun `ブロックした人だけのページは飛ばして、次のページを読む`() {
        give(people, listOf(item("a1", 100, "bad"), item("a2", 90, "bad")), listOf(item("a3", 80, "good")))

        val result = merger().advanced(start(people), blocked = setOf("bad"))

        assertEquals(listOf("a3"), result.ids)
        assertTrue(result.cursor.ended)
    }

    @Test
    fun `ちょうど20件で尽きたら、続きなしになる`() {
        give(people, List(20) { item("a%02d".format(it), 100L - it) })

        val result = merger().advanced(start(people))

        assertEquals(20, result.ids.size)
        assertTrue(result.cursor.ended)
    }
}
