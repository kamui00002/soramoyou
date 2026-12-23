// ⭐️ 組2 の画面が使う読み取りのモデル（いいね・今日のおすすめ・投稿の色）の変換の単体テスト（組1）
package com.yoshidometoru.soramoyou.data.model

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.DefaultPostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.read.RemoteImageUrlPolicy
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.postDocument
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull

/** 文書の値は他人が書いたものなので、欠け・型違い・道に使えない ID でも例外にせず、その 1 件（か 1 項目）だけを捨てることを確かめる。 */
class TabFeatureModelsTest {

    /** 読めるいいねの値を、[changes] だけ替えて変換する。 */
    private fun like(vararg changes: Pair<String, Any?>): LikeView? {
        val data = mapOf<String, Any?>("userId" to "u1", "postId" to "P1", "createdAt" to Timestamp(1_766_000_000L, 5))
        return LikeView.from(RawDocument("u1_P1", data + changes))
    }

    @Test
    fun `いいねは、いいねした人・投稿・日時を読む`() {
        assertEquals(LikeView(Uid("u1"), PostId("P1"), Instant.ofEpochSecond(1_766_000_000L, 5L)), like())
    }

    @Test
    fun `いいねは、欠けた値・型の違う値・投稿の道に使えないIDなら捨てる`() {
        assertNull(like("userId" to null))
        assertNull(like("userId" to 1L))
        assertNull(like("postId" to null))
        assertNull(like("postId" to ""))
        assertNull(like("postId" to "P1/comments/C1"))
        assertNull(like("createdAt" to null))
        assertNull(like("createdAt" to "2026-12-23"))
    }

    @Test
    fun `いいねと今日のおすすめは、FirestoreのIDに使えない値だけを捨てる`() {
        val unusable = listOf(".", "..", "____", "__P1__", "__P\n1__", "a".repeat(1_501), "空".repeat(501))
        for (id in unusable) {
            assertNull(like("postId" to id), "いいね: ${id.take(12)}")
            assertEquals(listOf("P1"), pick(listOf(id, "P1")), "おすすめ: ${id.take(12)}")
            assertFailsWith<IllegalArgumentException>("場所: ${id.take(12)}") { DocRef.post(PostId(id)) }
        }
        // 似ているが使える値は残す（捨てすぎない）
        val usable = listOf("...", "a.b", "__P1", "P1__", "___", "a".repeat(1_500), "空".repeat(500))
        for (id in usable) {
            assertEquals(PostId(id), like("postId" to id)?.postId, "いいね: ${id.take(12)}")
            assertEquals(listOf(id), pick(listOf(id)), "おすすめ: ${id.take(12)}")
            assertEquals("posts/$id", DocRef.post(PostId(id)).path)
        }
    }

    private fun pick(postIds: Any?): List<String>? =
        DailyPickView.from(RawDocument("2026-10-25", mapOf("postIds" to postIds)))?.postIds?.map { it.value }

    @Test
    fun `今日のおすすめの候補は、iOSのテストと同じ入力で同じ結果になる`() {
        // iOS: SoramoyouTests/DailyPickTests.swift の testParse…（入力と期待をそのまま写した）
        assertEquals(listOf("a", "b", "c", "d", "e"), pick(listOf("a", "b", "c", "d", "e")))
        assertEquals(listOf("a", "b"), pick(listOf("a", 1L, null, "b", true)))
        assertEquals(listOf("a", "b"), pick(listOf("", "a", "   ", "\n", "b")))
        assertEquals(listOf("a", "b"), pick(listOf("a", "x/y", "/z", "b")))
        assertEquals(listOf("a", "b", "c"), pick(listOf("a", "b", "a", "c", "b")))
        assertEquals(listOf("a", "b", "c", "d", "e"), pick(listOf("a", "b", "c", "d", "e", "f", "g")))
        assertEquals(listOf("a", "b", "c", "d", "e"), pick(listOf("", "a", "x/y", "b", "c", "d", "e", "f")))
        assertEquals(listOf("a", "b"), pick(listOf(" a ", "b")))
        assertNull(pick(null))
        assertNull(pick("a,b,c"))
        assertNull(pick(listOf(1L, 2L, 3L)))
        assertNull(pick(listOf("", "  ", "a/b")))
        assertNull(pick(emptyList<String>()))
        assertEquals("2026-10-25", DailyPickView.from(RawDocument("2026-10-25", mapOf("postIds" to listOf("a"))))?.dateKey)
    }

    @Test
    fun `今日のおすすめの場所は、鍵を文書のIDにする（空や区切りを含む鍵では作らない）`() {
        assertEquals("dailyPicks/2026-12-23", DocRef.dailyPick("2026-12-23").path)
        assertFailsWith<IllegalArgumentException> { DocRef.dailyPick("") }
        assertFailsWith<IllegalArgumentException> { DocRef.dailyPick("a/b") }
    }

    /** 読める投稿の `skyColors` を [value] にして変換した結果の色。 */
    private fun skyColorsOf(value: Any?): List<String>? {
        val document = postDocument("P1")
        val outcome = DefaultPostDocumentReader(RemoteImageUrlPolicy.PRODUCTION)
            .read(document.copy(data = document.data + ("skyColors" to value)))
        return assertIs<ReadOutcome.Ok>(outcome).post.skyColors
    }

    @Test
    fun `投稿の色は文字の配列だけを読み、形が違っても投稿は落とさない`() {
        assertEquals(listOf("#87CEEB", "#FFA07A"), skyColorsOf(listOf("#87CEEB", "#FFA07A")))
        assertNull(skyColorsOf(null))
        assertNull(skyColorsOf("#87CEEB"))
        assertNull(skyColorsOf(listOf("#87CEEB", 1L)))
    }
}
