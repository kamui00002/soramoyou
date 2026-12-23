// ⭐️ 検索の読み取りの単体テスト：読む形・変換・端末側の絞り込み・記録元
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.DefaultPostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.read.SearchCondition
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.RecordingRepositoryAnalytics
import com.yoshidometoru.soramoyou.data.repository.brokenPostDocument
import com.yoshidometoru.soramoyou.data.repository.postDocument
import com.yoshidometoru.soramoyou.data.repository.rawPage
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/**
 * 検索の読み取りが、条件の形だけで読み（サーバーから）、壊れた投稿だけを飛ばして `search_posts` で記録し、
 * 端末側の条件で絞ることを確かめる。期待値の出どころ：FirestoreService.swift:940-974（searchPosts。記録元 `search_posts`・読んだ後に絞る）、
 * PostQueryBuilder.swift:153（色の絞り込み）。
 */
class SearchRepositoryTest {

    private val analytics = RecordingRepositoryAnalytics()

    private fun repository(reader: FakeFirestoreReader) =
        DefaultSearchRepository(reader, DefaultPostDocumentReader(RemoteImageUrlPolicy.PRODUCTION), analytics)

    /** [id] の投稿のドキュメントに、絞り込みに使う項目を足したもの。 */
    private fun doc(id: String, extras: Map<String, Any?> = emptyMap()): RawDocument =
        postDocument(id).let { it.copy(data = it.data + extras) }

    @Test
    fun `条件の形のクエリを、サーバーから読む`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(doc("a"))))))

        repository(reader).search(SearchReadPlan(SearchCondition.Hashtag("夕焼け")))

        assertEquals(
            listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.SearchPosts(SearchCondition.Hashtag("夕焼け")) to ReadSource.SERVER),
            reader.queries,
        )
    }

    @Test
    fun `読んだ順（新しい順）のまま、表示用に変換して返す`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(doc("c"), doc("a"), doc("b"))))))

        val posts = assertIs<AppResult.Ok<List<PostView>>>(
            repository(reader).search(SearchReadPlan(SearchCondition.Color("#0000FF"))),
        ).value

        assertEquals(listOf(PostId("c"), PostId("a"), PostId("b")), posts.map { it.postId })
    }

    @Test
    fun `ハッシュタグで読んだ後に、色と時間帯と空の種類を端末側で絞る`() = runBlocking {
        val match = mapOf("skyColors" to listOf("#0000FF"), "timeOfDay" to "morning", "skyType" to "clear")
        val reader = FakeFirestoreReader(
            pages = listOf(
                AppResult.Ok(
                    rawPage(
                        listOf(
                            doc("match", match),
                            doc("otherColor", match + ("skyColors" to listOf("#FF0000"))),
                            doc("otherTime", match + ("timeOfDay" to "night")),
                            doc("otherSky", match + ("skyType" to "storm")),
                            doc("noFields"),
                        ),
                    ),
                ),
            ),
        )
        val plan = SearchReadPlan(SearchCondition.Hashtag("空"), color = "#0000FF", timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR)

        val posts = assertIs<AppResult.Ok<List<PostView>>>(repository(reader).search(plan)).value

        assertEquals(listOf(PostId("match")), posts.map { it.postId })
    }

    @Test
    fun `壊れた投稿だけを飛ばし、search_posts で記録する（色だけの検索も同じ）`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(doc("a"), brokenPostDocument("BROKEN"), doc("c"))))))

        val posts = assertIs<AppResult.Ok<List<PostView>>>(
            repository(reader).search(SearchReadPlan(SearchCondition.Color("#0000FF"))),
        ).value

        assertEquals(listOf(PostId("a"), PostId("c")), posts.map { it.postId })
        val event = analytics.events.single()
        assertEquals(EventName.POST_DECODE_FAILED, event.first)
        assertEquals(ParamValue.S("search_posts"), event.second["source"])
        assertEquals(ParamValue.S("posts/BROKEN"), event.second["path"])
    }

    @Test
    fun `取得の失敗はそのまま返し、ここでは記録しない`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Err(AppError.Network)))

        val result = repository(reader).search(SearchReadPlan(SearchCondition.Hashtag("空")))

        assertEquals(AppResult.Err(AppError.Network), result)
        assertTrue(analytics.errors.isEmpty())
    }
}
