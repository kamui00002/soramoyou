// ⭐️ タグ詳細の読み取りの単体テスト：読む形・変換・続きの有無と起点（変換前に読んだ件数で決める）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.remote.read.DefaultPostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.FeedPage
import com.yoshidometoru.soramoyou.data.repository.brokenPostDocument
import com.yoshidometoru.soramoyou.data.repository.postDocument
import com.yoshidometoru.soramoyou.data.repository.rawPage
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/**
 * 期待値の出どころ（iOS）：TagFeedService.swift:128-163（クエリ・壊れた 1 件だけを飛ばす・続きの有無と起点は実際に読んだ件数で決める）、
 * TagFeedService.swift:11-13（タグは正規化しない）、TagDetailViewModel.swift:53（1 ページ 20 件）。
 */
class TagFeedRepositoryTest {

    /** 読めずに飛ばした投稿の（道, 理由）。 */
    private val reported = mutableListOf<Pair<String, String>>()

    private fun repository(reader: FakeFirestoreReader) =
        DefaultTagFeedRepository(reader, DefaultPostDocumentReader(RemoteImageUrlPolicy.PRODUCTION)) { path, reason -> reported += path to reason }

    private fun fullPage() = (1..QuerySpec.TagPosts.PAGE_SIZE).map { postDocument("P$it") }

    @Test
    fun `タグと起点を、そのまま形に載せてサーバーから読む（タグは正規化しない）`() = runBlocking {
        val after = RawCursor("前のページの最後の1件")
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(fullPage()))))

        repository(reader).loadPage(" Sky/空 #", after)

        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.TagPosts(" Sky/空 #", after) to ReadSource.SERVER),
            reader.queries,
        )
    }

    @Test
    fun `満杯のページは続きありで、次の起点は生の最後の1件`() = runBlocking {
        val raw = rawPage(fullPage())
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(raw)))

        val page = assertIs<AppResult.Ok<FeedPage>>(repository(reader).loadPage("空", null)).value

        assertEquals((1..20).map { PostId("P$it") }, page.posts.map { it.postId })
        assertSame(raw.cursor, page.next)
        assertFalse(page.reachedEnd)
        assertEquals(0, page.skippedCount)
    }

    @Test
    fun `20件に満たないページは続きなし`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(postDocument("A"), postDocument("B"))))))

        val page = assertIs<AppResult.Ok<FeedPage>>(repository(reader).loadPage("空", null)).value

        assertTrue(page.reachedEnd)
    }

    @Test
    fun `壊れた投稿だけを飛ばし、飛ばした分を含めた満杯のページは続きありのまま`() = runBlocking {
        // 20 件中 1 件が壊れている：表示できるのは 19 件だが、続きはある（iOS: PostPage.isExhausted は読んだ件数で決める）
        val docs = fullPage().toMutableList().also { it[3] = brokenPostDocument("BROKEN") }
        val raw = rawPage(docs)
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(raw)))

        val page = assertIs<AppResult.Ok<FeedPage>>(repository(reader).loadPage("空", null)).value

        assertEquals(19, page.posts.size)
        assertEquals(1, page.skippedCount)
        assertFalse(page.reachedEnd)
        assertSame(raw.cursor, page.next)
    }

    @Test
    fun `全件が壊れたページでも、起点は進み、続きありのまま`() = runBlocking {
        val docs = (1..20).map { brokenPostDocument("B$it") }
        val raw = rawPage(docs)
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(raw)))

        val page = assertIs<AppResult.Ok<FeedPage>>(repository(reader).loadPage("空", null)).value

        assertTrue(page.posts.isEmpty())
        assertEquals(20, page.skippedCount)
        assertFalse(page.reachedEnd)
        assertSame(raw.cursor, page.next)
    }

    @Test
    fun `飛ばした投稿だけ、道と理由を残す`() = runBlocking {
        val docs = listOf(postDocument("A"), brokenPostDocument("BROKEN"), postDocument("B"))
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(docs))))

        repository(reader).loadPage("空", null)

        assertEquals(listOf("posts/BROKEN" to DefaultPostDocumentReader.REASON_MISSING_REQUIRED_FIELDS), reported)
    }

    @Test
    fun `取得の失敗はそのまま返す`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Err(AppError.PermissionDenied)))

        assertEquals(AppResult.Err(AppError.PermissionDenied), repository(reader).loadPage("空", null))
    }
}
