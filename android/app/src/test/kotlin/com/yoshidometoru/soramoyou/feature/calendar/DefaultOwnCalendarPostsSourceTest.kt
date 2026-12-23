// ⭐️ 自分の投稿の読み込みの本物（DefaultOwnCalendarPostsSource）の単体テスト：問い合わせの形・サーバー固定・壊れた 1 件の扱い・失敗の返し方
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.DefaultPostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.QuerySpec
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.RecordingRepositoryAnalytics
import com.yoshidometoru.soramoyou.data.repository.brokenPostDocument
import com.yoshidometoru.soramoyou.data.repository.postDocument
import com.yoshidometoru.soramoyou.data.repository.rawPage
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * 壊すと赤になる所（OwnCalendarPosts.kt の DefaultOwnCalendarPostsSource.load）：
 * ① `ReadSource.SERVER` を `ReadSource.DEFAULT` に変える → 問い合わせの形と読み取り元のテスト
 * ② `QuerySpec.OwnPostsForCalendar(uid)` を `QuerySpec.OwnPosts(uid)` などに変える → 同じテスト
 * ③ `PostDecodeSource.USER_POSTS` を別の記録元に変える → 壊れた 1 件のテスト
 * ④ `is AppResult.Err -> result` を空の成功に変える → 失敗をそのまま返すテスト
 */
class DefaultOwnCalendarPostsSourceTest {

    private val analytics = RecordingRepositoryAnalytics()

    private fun source(reader: FakeFirestoreReader) =
        DefaultOwnCalendarPostsSource(reader, DefaultPostDocumentReader(RemoteImageUrlPolicy.PRODUCTION), analytics)

    @Test
    fun `自分の投稿の問い合わせ 1 件だけを、サーバーから読む`() = runBlocking {
        // 既定のままだと、オフラインで 0 件の成功になり、投稿があるのに空のカレンダーを出す
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Ok(rawPage(listOf(postDocument("A"))))))

        val result = source(reader).load(Uid("me"))

        assertEquals(listOf<Pair<QuerySpec, ReadSource>>(QuerySpec.OwnPostsForCalendar(Uid("me")) to ReadSource.SERVER), reader.queries)
        assertEquals(listOf(PostId("A")), assertIs<AppResult.Ok<List<PostView>>>(result).value.map { it.postId })
    }

    @Test
    fun `壊れた 1 件は飛ばして、記録元 user_posts で post_decode_failed を送る`() = runBlocking {
        val reader = FakeFirestoreReader(
            pages = listOf(AppResult.Ok(rawPage(listOf(postDocument("A"), brokenPostDocument("BROKEN"), postDocument("C"))))),
        )

        val result = source(reader).load(Uid("me"))

        assertEquals(listOf(PostId("A"), PostId("C")), assertIs<AppResult.Ok<List<PostView>>>(result).value.map { it.postId })
        val event = analytics.events.single()
        assertEquals(EventName.POST_DECODE_FAILED, event.first)
        assertEquals(ParamValue.S("user_posts"), event.second["source"])
        assertEquals(ParamValue.S("posts/BROKEN"), event.second["path"])
        assertTrue(analytics.errors.isEmpty(), "壊れた 1 件は logError に回さない")
    }

    @Test
    fun `取得そのものの失敗は、そのまま返す`() = runBlocking {
        val reader = FakeFirestoreReader(pages = listOf(AppResult.Err(AppError.Network)))

        val result = source(reader).load(Uid("me"))

        assertEquals(AppResult.Err(AppError.Network), result)
        assertTrue(analytics.events.isEmpty())
    }
}
