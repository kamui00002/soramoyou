// ⭐️ コメント欄に何を出すかの単体テスト（android-comments 要件 1・2・4〜6・8.1・10.7）
package com.yoshidometoru.soramoyou.feature.comments

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CommentsUiStateTest {

    private val row = commentView("a")
    private val loaded = CommentListState(blockListKnown = true, firstLoaded = true, loading = false, reachedEnd = true)

    private fun content(state: CommentListState) = commentContentOf(state)

    // ── 一覧（要件 1.2・1.12・1.15〜1.18・1.22・1.23・6.2・6.4・6.6）──

    @Test
    fun `最初の読み込みの間は読み込み中を出し、送った行だけを出す`() {
        val loading = CommentListState(blockListKnown = true)
        assertEquals(CommentContent(emptyList(), null, CommentFooter.LOADING), content(loading))
        assertEquals(CommentContent(listOf(row), null, CommentFooter.LOADING), content(loading.copy(rows = listOf(row))))
    }

    @Test
    fun `ブロックの一覧を読めるまでは、送った行も出さない`() {
        val state = CommentListState(rows = listOf(row))
        assertEquals(CommentContent(emptyList(), null, CommentFooter.LOADING), content(state))
        assertEquals(CommentContent(emptyList(), null, CommentFooter.FAILED), content(state.copy(loading = false, error = AppError.Network)))
    }

    @Test
    fun `最初の読み込みの失敗は、0件と言わずに失敗を出す`() = assertEquals(
        CommentContent(emptyList(), null, CommentFooter.FAILED),
        content(CommentListState(blockListKnown = true, loading = false, error = AppError.Network)),
    )

    @Test
    fun `続きの読み込み中と失敗では、行を残す`() {
        val more = loaded.copy(rows = listOf(row), reachedEnd = false)
        assertEquals(CommentContent(listOf(row), null, CommentFooter.LOADING_MORE), content(more.copy(loadingMore = true)))
        assertEquals(CommentContent(listOf(row), null, CommentFooter.FAILED), content(more.copy(error = AppError.Network)))
        assertEquals(
            CommentContent(emptyList(), CommentMessage.NONE_VISIBLE, CommentFooter.FAILED),
            content(more.copy(rows = emptyList(), error = AppError.Network)),
        )
    }

    @Test
    fun `読み終えた一覧は、行と続きと除いた文書の有無で出し分ける`() {
        assertEquals(CommentContent(listOf(row), null, CommentFooter.LOAD_MORE), content(loaded.copy(rows = listOf(row), reachedEnd = false)))
        assertEquals(CommentContent(listOf(row), null, CommentFooter.NONE), content(loaded.copy(rows = listOf(row))))
        assertEquals(CommentContent(emptyList(), CommentMessage.NONE_VISIBLE, CommentFooter.LOAD_MORE), content(loaded.copy(reachedEnd = false)))
        assertEquals(CommentContent(emptyList(), CommentMessage.NONE_VISIBLE, CommentFooter.NONE), content(loaded.copy(hasHidden = true)))
        assertEquals(CommentContent(emptyList(), CommentMessage.EMPTY, CommentFooter.NONE), content(loaded))
    }

    // ── 名前と写真（要件 1.4〜1.7・1.10・1.11）──

    @Test
    fun `名前と写真は今のプロフィールを使い、読めなければコメントに残る方を使う`() {
        val comment = commentView("a").copy(authorName = "前の名前", authorPhotoUrl = "old")
        fun author(display: AuthorDisplay?) = commentAuthorOf(comment, display)
        assertEquals(CommentAuthor("前の名前", "old"), author(null))
        assertEquals(CommentAuthor("今の名前", "new"), author(AuthorDisplay.Named("今の名前", "new")))
        assertEquals(CommentAuthor("今の名前", null), author(AuthorDisplay.Named("今の名前", null)))
        assertEquals(CommentAuthor("ユーザー", "new"), author(AuthorDisplay.Fallback("new")))
        assertEquals(CommentAuthor("前の名前", "old"), author(AuthorDisplay.Fallback(null)))
    }

    @Test
    fun `使う名前が無いか空白だけなら、ユーザーと出す`() = listOf(null, "", " 　\n").forEach {
        assertEquals("ユーザー", commentAuthorOf(commentView("a").copy(authorName = it), null).name)
    }

    @Test
    fun `プロフィールを開けるのは、使えるIDの他人だけ`() {
        assertTrue(canOpenCommentAuthor(Uid("other"), viewer = Uid("me")))
        assertFalse(canOpenCommentAuthor(Uid("me"), viewer = Uid("me")))
        assertFalse(canOpenCommentAuthor(Uid(""), viewer = Uid("me")))
        assertFalse(canOpenCommentAuthor(Uid("a/b"), viewer = Uid("me")))
    }

    // ── 「…」の項目（要件 4.1・4.2・6.7・8.1）──

    @Test
    fun `項目は、見ている人と書いた人と投稿の持ち主で決まる`() {
        val me = Uid("me")
        val other = Uid("other")
        fun actions(writer: Uid, owner: Uid, canBlock: Boolean = writer != me) = commentActionsFor(writer, me, owner, canBlock)
        assertEquals(listOf(CommentAction.DELETE), actions(writer = me, owner = me))
        assertEquals(listOf(CommentAction.DELETE), actions(writer = me, owner = other))
        assertEquals(listOf(CommentAction.DELETE, CommentAction.BLOCK), actions(writer = other, owner = me))
        assertEquals(listOf(CommentAction.BLOCK), actions(writer = other, owner = Uid("third")))
        assertEquals(emptyList(), actions(writer = other, owner = Uid("third"), canBlock = false))
        assertEquals(emptyList(), commentActionsFor(other, viewer = null, postOwner = null, canBlock = true))
    }

    @Test
    fun `項目を押せるのは、つながっていてブロックの送信中でない間だけ`() {
        assertTrue(areCommentActionsEnabled(isOnline = true, isBlocking = false))
        assertFalse(areCommentActionsEnabled(isOnline = false, isBlocking = false))
        assertFalse(areCommentActionsEnabled(isOnline = true, isBlocking = true))
    }

    // ── 文字数と送信（要件 2.3〜2.7・3.7・3.15・8.1・10.7）──

    private fun canSend(input: CommentInputState, online: Boolean = true, accepts: Boolean = true) = canSendComment(input, online, accepts)

    @Test
    fun `文字数はUTF-16で数え、500まで送れる`() {
        val just = CommentInputState("🌤".repeat(250))
        assertEquals(500, just.trimmed.length)
        assertTrue(canSend(just))
        assertFalse(just.isTooLong)

        val over = CommentInputState("🌤".repeat(250) + "空")
        assertEquals(501, over.trimmed.length)
        assertFalse(canSend(over))
        assertTrue(over.isTooLong)
    }

    @Test
    fun `前後の空白は数えず、中の空白と改行は残す`() {
        val padded = CommentInputState(" \n" + "空".repeat(500) + "　\n")
        assertEquals(500, padded.trimmed.length)
        assertTrue(canSend(padded))
        assertEquals("朝の\n 空", CommentInputState(" 朝の\n 空 ").trimmed)
    }

    @Test
    fun `空白だけなら、0文字と出して送れない`() {
        val blank = CommentInputState(" 　\n")
        assertTrue(blank.showsLength)
        assertEquals(0, blank.trimmed.length)
        assertFalse(canSend(blank))
        assertFalse(CommentInputState("").showsLength)
    }

    @Test
    fun `送信中・オフライン・受け付けない投稿では送れない`() {
        val input = CommentInputState("空")
        assertTrue(canSend(input))
        assertFalse(canSend(input.copy(sending = true)))
        assertFalse(canSend(input, online = false))
        assertFalse(canSend(input, accepts = false))
    }
}
