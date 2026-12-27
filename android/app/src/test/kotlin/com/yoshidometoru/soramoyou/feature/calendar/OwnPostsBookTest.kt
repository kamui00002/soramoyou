// ⭐️ 自分の投稿の一覧（読み込みと、作った・消した知らせの反映）の単体テスト
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.PostId
import kotlin.test.Test
import kotlin.test.assertEquals

class OwnPostsBookTest {

    private fun OwnPostsBook.ids() = posts.map { it.postId.value }

    @Test
    fun `読み込んだ一覧は新しい順で、同じ投稿 ID は 1 件にまとめる`() {
        val book = OwnPostsBook()

        book.replaceWith(
            listOf(
                post("old", createdAt = at(2026, 6, 1)),
                post("new", createdAt = at(2026, 6, 3)),
                post("new", createdAt = at(2026, 6, 3)),
            ),
        )

        assertEquals(listOf("new", "old"), book.ids())
    }

    @Test
    fun `作った投稿は新しい順の位置に入る`() {
        val book = OwnPostsBook()
        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3)), post("c", createdAt = at(2026, 6, 1))))

        book.created(post("b", createdAt = at(2026, 6, 2)))
        book.created(post("z", createdAt = at(2026, 6, 9)))

        assertEquals(listOf("z", "a", "b", "c"), book.ids())
    }

    @Test
    fun `同じ ID の投稿を作り直したら、置き換えて二重にしない`() {
        // 再編集は同じ ID の文書を上書きする（iOS: CalendarDiaryViewModel.swift:40-45）。古い画像のまま残さない
        val book = OwnPostsBook()
        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3), caption = "古い")))

        book.created(post("a", createdAt = at(2026, 6, 3), caption = "新しい"))

        assertEquals(listOf("a"), book.ids())
        assertEquals("新しい", book.posts.single().caption)
    }

    @Test
    fun `消した投稿は除く`() {
        val book = OwnPostsBook()
        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3)), post("b", createdAt = at(2026, 6, 2))))

        book.deleted(PostId("a"))

        assertEquals(listOf("b"), book.ids())
    }

    @Test
    fun `読み直しの間に作った投稿は、読み直しの結果に無くても残る`() {
        val book = OwnPostsBook()
        book.beginRefresh()
        book.created(post("made", createdAt = at(2026, 6, 9)))

        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3))))

        assertEquals(listOf("made", "a"), book.ids())
    }

    @Test
    fun `読み直しの間に消した投稿は、読み直しの結果に入っていても戻らない`() {
        val book = OwnPostsBook()
        book.beginRefresh()
        book.deleted(PostId("a"))

        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3)), post("b", createdAt = at(2026, 6, 2))))

        assertEquals(listOf("b"), book.ids())
    }

    @Test
    fun `次の読み直しを始めたら、前の読み直しの間の知らせは持ち越さない`() {
        val book = OwnPostsBook()
        book.beginRefresh()
        book.deleted(PostId("a"))
        book.replaceWith(emptyList())

        book.beginRefresh()
        book.replaceWith(listOf(post("a", createdAt = at(2026, 6, 3))))

        assertEquals(listOf("a"), book.ids())
    }

    @Test
    fun `捨てると空になり、持ち越した知らせも消える`() {
        val book = OwnPostsBook()
        book.created(post("a", createdAt = at(2026, 6, 3)))

        book.clear()
        book.replaceWith(emptyList())

        assertEquals(emptyList(), book.ids())
    }
}
