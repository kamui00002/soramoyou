// ⭐️ コメント欄の動きの単体テスト（android-comments 要件 1〜6・8・10）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.lifecycle.SavedStateHandle
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.COMMENT_ID_TAKEN
import com.yoshidometoru.soramoyou.data.repository.CommentDeleteResult
import com.yoshidometoru.soramoyou.data.repository.CommentPage
import com.yoshidometoru.soramoyou.data.repository.CommentSendResult
import com.yoshidometoru.soramoyou.data.repository.CommentSubmission
import com.yoshidometoru.soramoyou.data.repository.CommentView
import com.yoshidometoru.soramoyou.feature.FakeWriteGate
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.afterProcessDeath
import com.yoshidometoru.soramoyou.feature.feed.FakeAuthorProfileCache
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.feed.cursor
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.feature.moderation.FakeModerationRepository
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.MutableStateFlow

/** 見ている人は `me`、投稿の持ち主は `owner`。コメントは、指定が無ければ、ID から決まる他人が書いたもの。 */
class CommentsViewModelTest {

    private val repository = FakeCommentRepository()
    private val blockList = FakeBlockListRepository()
    private val authors = FakeAuthorProfileCache()
    private val moderation = FakeModerationRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val online = MutableStateFlow(true)
    private val blockedUsers = BlockedUsers()
    private var savedState = SavedStateHandle()
    private var clock = Instant.parse("2026-12-29T00:00:00Z")

    private fun viewModel() = CommentsViewModel(
        repository, blockList, authors, moderation, FakeWriteGate(setOf(WriteCapability.COMMENT, WriteCapability.BLOCK)), analytics, online,
        { Uid("me") }, blockedUsers, savedState, immediateScope(), { clock },
    )

    private fun target(comments: Long? = 5, owner: String = "owner"): PostView = post("p", owner).copy(commentsCount = comments, hasLikesCount = true)

    private val lost = AppResult.Err(AppError.Network)

    private fun started(post: PostView = target()) = viewModel().also { it.onPost(post) }

    /** 待っている最後のページに返す。[more] は続きがあるか。 */
    private fun answer(vararg comments: CommentView, more: Boolean = false, skipped: Int = 0, next: RawCursor = cursor("next")) {
        repository.pages.last().answer.complete(AppResult.Ok(CommentPage(comments.toList(), skipped, next, reachedEnd = !more)))
    }

    private fun failPage() = repository.pages.last().answer.complete(lost)

    /** 最初のページまで読み終えた画面。 */
    private fun loaded(vararg comments: CommentView, more: Boolean = false, post: PostView = target()) =
        started(post).also { answer(*comments, more = more) }

    private fun CommentsViewModel.content() = commentContentOf(state.value.list)
    private fun CommentsViewModel.ids() = content().rows.map { it.id }
    private fun CommentsViewModel.shownCount() = state.value.count.shown

    private fun CommentsViewModel.type(text: String) = apply { onDraftChange(text) }

    private fun lastSubmission(): CommentSubmission = repository.sends.last().request

    private fun viewOf(sent: CommentSubmission) = CommentView(sent.id, Uid("me"), sent.content, sent.createdAt, "私", null)

    /** 待っている最後の送信を、いま書けたことにする。 */
    private fun finishSend() = repository.sends.last().answer.complete(AppResult.Ok(CommentSendResult.Created(viewOf(lastSubmission()))))

    private fun failSend(error: AppError = AppError.Network) = repository.sends.last().answer.complete(AppResult.Err(error))

    private fun CommentsViewModel.delete(comment: CommentView) = apply {
        requestDelete(comment)
        confirmDelete()
    }

    private fun finishDelete(result: CommentDeleteResult) = repository.deletes.last().answer.complete(AppResult.Ok(result))

    // ── 読み込み（要件 1.1・1.2・1.12〜1.18・1.21・6.2・6.3）──

    @Test
    fun `投稿を表示できるまで何も読まず、表示できたらブロックの一覧の後に1ページ目を読む`() {
        val vm = viewModel()
        assertEquals(0, blockList.calls)

        blockList.holds = true
        vm.onPost(target())
        assertEquals(1, blockList.calls)
        assertEquals(0, repository.pages.size)

        blockList.completeLast(AppResult.Ok(emptySet()))
        assertEquals(listOf<RawCursor?>(null), repository.pages.map { it.request })
        assertEquals(CommentFooter.LOADING, vm.content().footer)

        answer(commentView("a"), commentView("b"), more = true)
        assertEquals(CommentContent(listOf(commentView("a"), commentView("b")), null, CommentFooter.LOAD_MORE), vm.content())
        assertEquals(listOf(setOf(Uid("u-a"), Uid("u-b"))), authors.ensureCalls)
    }

    @Test
    fun `同じ投稿が届き直しても、読み直した投稿が届いても、コメントは読み直さない`() {
        val first = target()
        val vm = loaded(commentView("a"), post = first)
        vm.onPost(first)
        vm.onPost(target())
        assertEquals(1, repository.pages.size)
        assertEquals(listOf("a"), vm.ids())
    }

    @Test
    fun `ブロックの一覧を読めなければ、コメントを読まずに失敗を出し、再試行で読む`() {
        blockList.result = lost
        val vm = started()
        assertEquals(0, repository.pages.size)
        assertEquals(CommentContent(emptyList(), null, CommentFooter.FAILED), vm.content())
        // 失敗の記録は、ブロックの一覧の部品が済ませている
        assertEquals(emptyList(), analytics.errors)

        blockList.result = AppResult.Ok(emptySet())
        vm.retry()
        answer(commentView("a"))
        assertEquals(listOf("a"), vm.ids())
    }

    @Test
    fun `1ページ目の失敗の後の再試行でブロックの一覧を読めなくても、前に読めた一覧で除く`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = started()
        failPage()
        assertEquals(CommentFooter.FAILED, vm.content().footer)
        assertEquals(listOf(AppError.Network to CommentsViewModel.LOAD_CONTEXT), analytics.errors.map { it.first to it.second })

        blockList.result = lost
        vm.retry()
        assertEquals(CommentFooter.LOADING, vm.content().footer)
        answer(commentView("a", "bad"), commentView("b"))
        assertEquals(listOf("b"), vm.ids())
    }

    @Test
    fun `失敗がオフラインの間に起きたかを覚える`() {
        val vm = started()
        online.value = false
        failPage()
        assertTrue(vm.state.value.list.failedWhileOffline)

        online.value = true
        vm.retry()
        assertFalse(vm.state.value.list.failedWhileOffline)
        failPage()
        assertFalse(vm.state.value.list.failedWhileOffline)
    }

    @Test
    fun `続きは最後の起点から読んで末尾に足し、同じコメントを二重に並べない`() {
        val from = cursor("20")
        val vm = started()
        answer(commentView("a"), commentView("b"), more = true, next = from)
        vm.loadMore()
        vm.loadMore()
        assertEquals(listOf(null, from), repository.pages.map { it.request })
        assertEquals(CommentFooter.LOADING_MORE, vm.content().footer)

        answer(commentView("b"), commentView("c"))
        assertEquals(CommentContent(listOf("a", "b", "c").map { commentView(it) }, null, CommentFooter.NONE), vm.content())
        vm.loadMore()
        assertEquals(2, repository.pages.size)
    }

    @Test
    fun `続きの失敗では行を残し、再試行で続きだけを読む`() {
        val vm = loaded(commentView("a"), more = true)
        vm.loadMore()
        failPage()
        assertEquals(CommentContent(listOf(commentView("a")), null, CommentFooter.FAILED), vm.content())
        assertEquals(listOf(CommentsViewModel.LOAD_MORE_CONTEXT), analytics.errors.map { it.second })

        vm.retry()
        assertEquals(1, blockList.calls)
        assertEquals("next", repository.pages.last().request?.token)
        answer(commentView("b"))
        assertEquals(listOf("a", "b"), vm.ids())
    }

    @Test
    fun `最初の読み込みの間は、続きも再試行も始めない`() {
        val vm = started()
        vm.loadMore()
        vm.retry()
        assertEquals(1, repository.pages.size)
    }

    // ── 除いた・飛ばした文書（要件 1.22・6.1・6.4〜6.6）──

    @Test
    fun `表示できる行が無いページが続いても、1回の操作で読むのは3ページまで`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        val vm = started()
        repeat(2) { answer(commentView("b$it", "bad"), more = true) }
        assertEquals(CommentFooter.LOADING, vm.content().footer)
        answer(skipped = 20, more = true)
        assertEquals(3, repository.pages.size)
        assertEquals(CommentContent(emptyList(), CommentMessage.NONE_VISIBLE, CommentFooter.LOAD_MORE), vm.content())

        vm.loadMore()
        answer(commentView("x", "bad"), more = true)
        answer(commentView("a"), more = true)
        assertEquals(5, repository.pages.size)
        assertEquals(listOf("a"), vm.ids())
    }

    @Test
    fun `1回の操作で続けて読むときは前のページの次から読み、途中の失敗の後も続きから読む`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        // カーソルは同じ物かどうかで比べるので、渡した物をそのまま期待に使う
        val first = cursor("p1")
        val second = cursor("p2")
        val vm = started()
        answer(commentView("b1", "bad"), more = true, next = first)
        answer(commentView("b2", "bad"), more = true, next = second)
        failPage()
        assertEquals(CommentFooter.FAILED, vm.content().footer)

        vm.retry()
        answer(commentView("a"))
        assertEquals(listOf(null, first, second, second), repository.pages.map { it.request })
        assertEquals(listOf("a"), vm.ids())
    }

    @Test
    fun `ブロックした人だけか、壊れた文書だけなら、まだ無いとは言わない`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        assertEquals(CommentMessage.NONE_VISIBLE, loaded(commentView("a", "bad")).content().message)

        val broken = started()
        answer(skipped = 1)
        assertEquals(CommentMessage.NONE_VISIBLE, broken.content().message)
        assertEquals(CommentMessage.EMPTY, loaded().content().message)
    }

    // ── ブロック（要件 6.8〜6.13・8.1）──

    @Test
    fun `ブロックの知らせで行を消し、続きのページでも除く`() {
        val vm = loaded(commentView("a", "bad"), commentView("b"), more = true)
        blockedUsers.notify(Uid("bad"))
        assertEquals(listOf("b"), vm.ids())

        vm.loadMore()
        answer(commentView("c", "bad"), commentView("d"))
        assertEquals(listOf("b", "d"), vm.ids())
    }

    @Test
    fun `読んでいる途中のブロックも除く`() {
        blockList.holds = true
        val vm = started()
        blockedUsers.notify(Uid("bad1"))
        // 知らせの前に作られた一覧が届く
        blockList.completeLast(AppResult.Ok(emptySet()))
        blockedUsers.notify(Uid("bad2"))
        answer(commentView("a", "bad1"), commentView("b", "bad2"), commentView("c"), more = true)
        assertEquals(listOf("c"), vm.ids())

        vm.loadMore()
        blockedUsers.notify(Uid("bad3"))
        answer(commentView("d", "bad3"))
        assertEquals(CommentContent(listOf(commentView("c")), null, CommentFooter.NONE), vm.content())
    }

    @Test
    fun `ブロックで最後の行が消えたら、表示できるコメントが無いと出す`() {
        val vm = loaded(commentView("a", "bad"))
        blockedUsers.notify(Uid("bad"))
        assertEquals(CommentContent(emptyList(), CommentMessage.NONE_VISIBLE, CommentFooter.NONE), vm.content())
        assertEquals(5, vm.shownCount())
    }

    @Test
    fun `持ち主でない人のブロックでは行だけを消し、持ち主のブロックでは閉じる合図を出す`() {
        val vm = loaded(commentView("a", "bad"), commentView("b", "owner"))
        vm.requestBlock(commentView("a", "bad"))
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Ok(Unit))
        assertEquals(listOf(Uid("bad")), moderation.blockCalls)
        assertEquals(listOf("b"), vm.ids())
        assertFalse(vm.state.value.isOwnerBlocked)

        vm.requestBlock(commentView("b", "owner"))
        vm.moderation.confirmBlock()
        moderation.completeLast(AppResult.Ok(Unit))
        assertTrue(vm.state.value.isOwnerBlocked)
    }

    @Test
    fun `ブロックに失敗したら行を残す`() {
        val vm = loaded(commentView("a", "bad"))
        vm.requestBlock(commentView("a", "bad"))
        vm.moderation.confirmBlock()
        moderation.completeLast(lost)
        assertEquals(listOf("a"), vm.ids())
        assertEquals(AppError.Network, vm.moderation.state.value.failure?.error)
    }

    @Test
    fun `自分はブロックできず、確認の間に切れたら確認を閉じて何も書かない`() {
        val vm = loaded(commentView("a", "bad"), commentView("m", "me"))
        vm.requestBlock(commentView("m", "me"))
        assertFalse(vm.moderation.state.value.confirmingBlock)

        vm.requestBlock(commentView("a", "bad"))
        assertTrue(vm.moderation.state.value.confirmingBlock)
        online.value = false
        assertFalse(vm.moderation.state.value.confirmingBlock)
        vm.moderation.confirmBlock()
        assertEquals(emptyList(), moderation.blockCalls)
    }

    @Test
    fun `解除した人のコメントは、次に開いた画面から出る`() {
        blockList.result = AppResult.Ok(setOf(Uid("bad")))
        assertEquals(emptyList(), loaded(commentView("a", "bad")).ids())
        blockList.result = AppResult.Ok(emptySet())
        assertEquals(listOf("a"), loaded(commentView("a", "bad")).ids())
    }

    // ── 送信（要件 3・5.4・5.7・8.2・8.3）──

    @Test
    fun `送信は前後を除いた本文を押した時刻で1回だけ送り、届いたら先頭に1行足して入力を空にする`() {
        val vm = loaded(commentView("a")).type(" 朝の空 ")
        vm.send()
        vm.send()
        assertTrue(vm.state.value.input.sending)
        vm.type("送信中の入力")
        assertEquals(" 朝の空 ", vm.state.value.input.draft)

        assertEquals(1, repository.sends.size)
        val sent = lastSubmission()
        assertEquals("p" to "朝の空", sent.postId.value to sent.content)
        assertEquals(clock, sent.createdAt)
        assertEquals(sent.id.uppercase(), sent.id)

        finishSend()
        assertEquals(listOf(sent.id, "a"), vm.ids())
        assertEquals(CommentInputState(sent = true), vm.state.value.input)
        assertEquals(6, vm.shownCount())
        assertEquals(setOf(Uid("me")), authors.ensureCalls.last())
        assertEquals(emptySet(), savedState.keys())

        vm.type("次")
        assertFalse(vm.state.value.input.sent)
        vm.send()
        assertNotEquals(sent.id, lastSubmission().id)
    }

    @Test
    fun `失敗したら文字を残し、本文を変えずに送り直すと同じIDと新しい時刻で送る`() {
        val vm = loaded().type("空")
        vm.send()
        failSend()
        assertEquals(CommentInputState("空", error = AppError.Network), vm.state.value.input)
        assertEquals(5, vm.shownCount())
        assertEquals(emptyList(), vm.ids())

        val first = lastSubmission()
        clock = clock.plusSeconds(3600)
        // 打ち直して元の文に戻し、前後の空白だけを足しても、同じコメントのまま
        vm.type("").type("空 ").send()
        assertEquals(first.copy(createdAt = clock), lastSubmission())
        assertNull(vm.state.value.input.error)
    }

    @Test
    fun `失敗の後に本文を変えたら、新しいIDで送る`() {
        val vm = loaded().type("空")
        vm.send()
        failSend()
        vm.type("空2").send()
        assertNotEquals(repository.sends[0].request.id, repository.sends[1].request.id)
    }

    @Test
    fun `前の送信が届いていたら、サーバーにある文書を行にして件数を1増やす`() {
        val vm = loaded().type("空")
        vm.send()
        failSend()
        vm.send()
        val existing = viewOf(repository.sends[0].request).copy(authorName = "前の名前", createdAt = Instant.EPOCH)
        repository.sends.last().answer.complete(AppResult.Ok(CommentSendResult.AlreadyThere(existing)))
        assertEquals(listOf(existing), vm.content().rows)
        assertEquals(6, vm.shownCount())
    }

    @Test
    fun `IDが使えなかったら、次は新しいIDで送る`() {
        val vm = loaded().type("空")
        vm.send()
        failSend(COMMENT_ID_TAKEN)
        assertEquals("空", vm.state.value.input.draft)
        vm.send()
        assertNotEquals(repository.sends[0].request.id, repository.sends[1].request.id)
    }

    @Test
    fun `送信中に落ちて戻っても、本文を変えなければ同じIDで送る`() {
        loaded().type("空").send()
        savedState = savedState.afterProcessDeath()
        val restored = loaded()
        assertEquals("空", restored.state.value.input.draft)
        restored.send()
        assertEquals(repository.sends[0].request.id, repository.sends[1].request.id)
    }

    @Test
    fun `失敗の後に本文を変えて送っている間に落ちて戻っても、同じIDで送る`() {
        val vm = loaded().type("空")
        vm.send()
        failSend()
        vm.type("空2").send()
        savedState = savedState.afterProcessDeath()
        loaded().send()
        assertEquals(repository.sends[1].request.id, repository.sends[2].request.id)
    }

    @Test
    fun `書きかけだけが保存された後に送って落ちても、同じIDで送る`() {
        val vm = loaded().type("空")
        val saved = savedState.afterProcessDeath()
        vm.send()
        savedState = saved.afterProcessDeath()
        loaded().send()
        assertEquals(repository.sends[0].request.id, repository.sends[1].request.id)

        // 戻った文を全部消して、同じ文を打ち直しても同じ
        savedState = saved
        loaded().type("").type("空").send()
        assertEquals(repository.sends[0].request.id, repository.sends[2].request.id)
    }

    @Test
    fun `上限を超えた入力は、送らずにそのまま残す`() {
        val long = "空".repeat(501)
        val vm = loaded().type(long)
        vm.send()
        assertEquals(0, repository.sends.size)
        assertEquals(long, vm.state.value.input.draft)
    }

    @Test
    fun `オフラインの間は送らず、入力と行を残し、戻ったら送れる`() {
        val vm = loaded(commentView("a"))
        online.value = false
        vm.type("空").send()
        assertEquals(0, repository.sends.size)
        assertEquals(listOf("a"), vm.ids())
        online.value = true
        vm.send()
        assertEquals("空", lastSubmission().content)
    }

    @Test
    fun `件数の項目が無い投稿では送らず、行は出す`() {
        val vm = loaded(commentView("a"), post = target(comments = null)).type("空")
        vm.send()
        assertEquals(0, repository.sends.size)
        assertEquals(listOf("a"), vm.ids())
        assertEquals(0, vm.shownCount())
    }

    @Test
    fun `1ページ目より先に届いた送信の行は、先頭に1つだけ残る`() {
        val vm = started().type("空")
        vm.send()
        finishSend()
        val sent = viewOf(lastSubmission())
        assertEquals(CommentContent(listOf(sent), null, CommentFooter.LOADING), vm.content())
        answer(commentView("b"), sent, commentView("a"))
        assertEquals(listOf(sent.id, "b", "a"), vm.ids())
    }

    @Test
    fun `送信の返事より先に1ページ目で届いた自分の行は、返事の後も1つだけ残る`() {
        val vm = started().type("空")
        vm.send()
        val mine = viewOf(lastSubmission())
        answer(mine, commentView("a"))
        assertEquals(listOf(mine.id, "a"), vm.ids())

        repository.sends.last().answer.complete(AppResult.Ok(CommentSendResult.AlreadyThere(mine)))
        assertEquals(listOf(mine.id, "a"), vm.ids())
        assertEquals(6, vm.shownCount())
    }

    @Test
    fun `ブロックの一覧を読めない間は送った行も出さず、読めた後に出す`() {
        blockList.result = lost
        val vm = started().type("空")
        vm.send()
        finishSend()
        assertEquals(emptyList(), vm.ids())

        blockList.result = AppResult.Ok(emptySet())
        vm.retry()
        assertEquals(listOf(lastSubmission().id), vm.ids())
    }

    // ── 削除（要件 4・5.5〜5.7・6.11・8.1）──

    private val mine = commentView("m", "me")

    @Test
    fun `確認を経て1回だけ消し、行を消して件数を1減らす`() {
        val vm = loaded(mine, commentView("a"))
        vm.confirmDelete()
        assertEquals(0, repository.deletes.size)

        vm.requestDelete(mine)
        assertEquals(mine, vm.state.value.confirmingDelete)
        vm.confirmDelete()
        vm.confirmDelete()
        assertEquals(listOf("p" to "m"), repository.deletes.map { it.request.first.value to it.request.second })
        assertNull(vm.state.value.confirmingDelete)
        assertEquals(setOf("m"), vm.state.value.deletingIds)
        vm.requestDelete(mine)
        assertNull(vm.state.value.confirmingDelete)

        finishDelete(CommentDeleteResult.COUNTED)
        assertEquals(listOf("a"), vm.ids())
        assertEquals(4, vm.shownCount())
        assertEquals(emptySet(), vm.state.value.deletingIds)
        assertEquals("m", vm.state.value.deletedToAnnounce)
        vm.onDeletionAnnounced()
        assertNull(vm.state.value.deletedToAnnounce)
    }

    @Test
    fun `件数を減らせなかった削除と、もう無かった削除では、行だけを消す`() =
        listOf(CommentDeleteResult.ONLY_COMMENT, CommentDeleteResult.GONE).forEach { result ->
            val vm = loaded(mine).delete(mine)
            finishDelete(result)
            assertEquals(emptyList(), vm.ids())
            assertEquals(5, vm.shownCount(), result.name)
        }

    @Test
    fun `取り消したら何も書かない`() {
        val vm = loaded(mine)
        vm.requestDelete(mine)
        vm.cancelDelete()
        vm.confirmDelete()
        assertEquals(0, repository.deletes.size)
        assertEquals(listOf("m"), vm.ids())
    }

    @Test
    fun `失敗したら行と件数を残して知らせ、もう一度消せる`() {
        val vm = loaded(mine).delete(mine)
        repository.deletes.last().answer.complete(lost)
        assertEquals(listOf("m"), vm.ids())
        assertEquals(5, vm.shownCount())
        assertEquals(AppError.Network, vm.state.value.deleteError)
        vm.dismissDeleteFailure()
        assertNull(vm.state.value.deleteError)
        vm.delete(mine)
        assertEquals(2, repository.deletes.size)
    }

    @Test
    fun `消せるのは自分のコメントか、自分の投稿のコメントだけ`() {
        val vm = loaded(commentView("a"))
        vm.requestDelete(commentView("a"))
        assertNull(vm.state.value.confirmingDelete)

        val own = loaded(commentView("a"), post = target(owner = "me"))
        own.requestDelete(commentView("a"))
        assertEquals("a", own.state.value.confirmingDelete?.id)
    }

    @Test
    fun `オフラインの間は、確認を出さず、出ている確認からも送らない`() {
        val vm = loaded(mine)
        vm.requestDelete(mine)
        online.value = false
        vm.confirmDelete()
        assertEquals(0, repository.deletes.size)
        vm.cancelDelete()
        vm.requestDelete(mine)
        assertNull(vm.state.value.confirmingDelete)
    }

    @Test
    fun `自分で最後の行を消したら、まだ無いと出す`() {
        val vm = loaded(mine).delete(mine)
        finishDelete(CommentDeleteResult.COUNTED)
        assertEquals(CommentContent(emptyList(), CommentMessage.EMPTY, CommentFooter.NONE), vm.content())
    }

    @Test
    fun `送ってすぐ消した行は、遅れて届いた1ページ目で戻らない`() {
        val vm = started().type("空")
        vm.send()
        finishSend()
        val sent = viewOf(lastSubmission())
        vm.delete(sent)
        finishDelete(CommentDeleteResult.COUNTED)
        answer(sent)
        assertEquals(CommentContent(emptyList(), CommentMessage.EMPTY, CommentFooter.NONE), vm.content())
    }

    @Test
    fun `その人をブロックしたら、出していた削除の確認を閉じる`() {
        val vm = loaded(commentView("a", "bad"), commentView("b"), post = target(owner = "me"))
        vm.requestDelete(commentView("b"))
        blockedUsers.notify(Uid("bad"))
        assertEquals("b", vm.state.value.confirmingDelete?.id)
        blockedUsers.notify(Uid("u-b"))
        assertNull(vm.state.value.confirmingDelete)
    }

    // ── 件数（要件 5.3・5.5・5.8）──

    @Test
    fun `件数は0で止まり、次の送信で1になる`() {
        val vm = loaded(commentView("a"), post = target(comments = 0, owner = "me")).delete(commentView("a"))
        finishDelete(CommentDeleteResult.COUNTED)
        assertEquals(0, vm.shownCount())
        vm.type("空").send()
        finishSend()
        assertEquals(1, vm.shownCount())
    }

    @Test
    fun `読み直した投稿の件数で置き換え、同じ投稿なら動かした分を残す`() {
        val first = target(comments = 5)
        val vm = loaded(post = first).type("空")
        vm.send()
        finishSend()
        vm.onPost(first)
        assertEquals(6, vm.shownCount())
        vm.onPost(target(comments = 9))
        assertEquals(9, vm.shownCount())
        vm.onPost(target(comments = -1))
        assertEquals(0, vm.shownCount())
    }
}
