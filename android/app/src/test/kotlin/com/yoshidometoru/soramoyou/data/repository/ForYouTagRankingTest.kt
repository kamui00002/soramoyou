// ⭐️ 補いのタグの選び方の単体テスト（android-for-you 要件 3.9・3.10。期待値は iOS の TagFeedServiceTests を写した）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.data.remote.RawDocument
import kotlin.test.Test
import kotlin.test.assertEquals

class ForYouTagRankingTest {

    private fun tagged(vararg tags: Any?) = RawDocument("p", mapOf("hashtags" to tags.toList()))

    @Test
    fun `使った投稿の多い順に選ぶ`() {
        val posts = listOf(tagged("夕焼け", "空"), tagged("空"), tagged("空", "夕焼け"), tagged("雲"))
        assertEquals(listOf("空", "夕焼け", "雲"), rankForYouTags(posts))
    }

    @Test
    fun `上から10個までにする`() {
        val posts = List(12) { tagged("t%02d".format(it)) }
        assertEquals(List(10) { "t%02d".format(it) }, rankForYouTags(posts))
        assertEquals(listOf("t00", "t01"), rankForYouTags(posts, limit = 2))
    }

    @Test
    fun `上限が0以下のときと、投稿が無いときは空`() {
        assertEquals(emptyList(), rankForYouTags(listOf(tagged("空")), limit = 0))
        assertEquals(emptyList(), rankForYouTags(listOf(tagged("空")), limit = -1))
        assertEquals(emptyList(), rankForYouTags(emptyList()))
    }

    @Test
    fun `同じ投稿の中の同じタグは1回と数える`() {
        assertEquals(listOf("雲", "空"), rankForYouTags(listOf(tagged("空", "空", "空"), tagged("雲"), tagged("雲"))))
    }

    @Test
    fun `同じ数のタグは名前の昇順に並べる`() {
        assertEquals(listOf("a", "b", "c"), rankForYouTags(listOf(tagged("c", "a", "b"))))
    }

    @Test
    fun `空白だけのタグを除き、前後の空白が付いたタグはそのまま残す`() {
        assertEquals(listOf(" 空 "), rankForYouTags(listOf(tagged("", " ", "　", " 空 "))))
    }

    @Test
    fun `大文字と小文字、全角と半角は別のタグとして数える`() {
        assertEquals(setOf("Sky", "sky", "Ｓｋｙ"), rankForYouTags(listOf(tagged("Sky", "sky", "Ｓｋｙ"))).toSet())
    }

    @Test
    fun `タグの無い投稿と、文字列でない要素が混じる投稿は、タグなしとして数える`() {
        val posts = listOf(
            RawDocument("none", emptyMap()),
            RawDocument("text", mapOf("hashtags" to "空")),
            tagged("雲", 1L),
            tagged("雲", null),
            tagged("虹"),
        )
        assertEquals(listOf("虹"), rankForYouTags(posts))
    }

    @Test
    fun `写真を表示できない投稿のタグも数える`() {
        val withoutPhoto = RawDocument("p", mapOf("userId" to "me", "images" to emptyList<Any>(), "hashtags" to listOf("空")))
        assertEquals(listOf("空"), rankForYouTags(listOf(withoutPhoto)))
    }
}
