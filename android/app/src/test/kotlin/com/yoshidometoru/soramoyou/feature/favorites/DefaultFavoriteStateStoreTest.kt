// ⭐️ お気に入りの共有の状態の単体テスト（android-favorites 要件 1・2・7.6・7.10・7.11・9.8。設計の「状態の移り方」の表）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteStateStore
import com.yoshidometoru.soramoyou.data.repository.FavoriteCheck
import com.yoshidometoru.soramoyou.data.repository.FavoriteOutcome
import com.yoshidometoru.soramoyou.data.repository.favoriteShownPosts
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

class DefaultFavoriteStateStoreTest {

    private val p = PostId("P")
    private val q = PostId("Q")
    private var signedIn: Uid? = Uid("ME")
    private val repository = FakeFavoriteRepository()
    private val analytics = RecordingAnalytics()
    private val session = FakeSessionManager()
    private val store = DefaultFavoriteStateStore(repository, analytics, { signedIn }, session)

    private fun saved(postId: PostId = p): Boolean? = store.known.value[postId]?.isSaved

    /**
     * 失敗したら、返事を待っている呼び出しを全部やめさせてから終わる。書き込みは取り消しでは止まらないので、
     * そのままだと、赤になるはずの試験が、返事を待ち続けて終わらない。
     */
    private fun storeTest(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        withTimeout(TIMEOUT_MILLIS) {
            try {
                block()
            } catch (e: Throwable) {
                (repository.writes + repository.checks).forEach { it.answer.cancel() }
                throw e
            }
        }
    }

    /** 最初に中断するところまで今すぐ進める（通信中・確認中の状態を作るため）。 */
    private fun <T> CoroutineScope.begin(block: suspend () -> T): Deferred<T> = async(start = CoroutineStart.UNDISPATCHED) { block() }

    /** [postId] をサーバーの状態 [isSaved] として確かめる。 */
    private suspend fun CoroutineScope.seed(isSaved: Boolean, postId: PostId = p) {
        val check = begin { store.refresh(listOf(postId)) }
        repository.checks.last().answer.complete(FavoriteCheck(mapOf(postId to isSaved), null))
        check.await()
    }

    // ── 押す（要件 1.1・1.2・1.7・1.9）──

    @Test
    fun `押したら返事の前に望む状態になり、成功しても変わらない`() = storeTest {
        // 1 行 = 押す前（null は確かめていない）と、望む状態
        for ((before, desired) in listOf(null to true, false to true, true to false)) {
            session.clearLocalUserData()
            before?.let { seed(it) }

            val press = begin { store.toggle(p) }
            assertEquals(desired, saved(), "押した直後（前は $before）")
            assertEquals(p to desired, repository.writes.last().request)
            repository.writes.last().answer.complete(AppResult.Ok(Unit))

            assertEquals(FavoriteOutcome.Done(desired), press.await())
            assertEquals(desired, saved())
        }
    }

    @Test
    fun `失敗したら、押す前の値へ番号ごと戻す（確かめていなければ、確かめていないに戻す）`() = storeTest {
        for (before in listOf(null, false, true)) {
            session.clearLocalUserData()
            before?.let { seed(it) }
            val known = store.known.value

            val press = begin { store.toggle(p) }
            repository.writes.last().answer.complete(AppResult.Err(AppError.Network))

            assertEquals(FavoriteOutcome.Failed(desired = before != true, AppError.Network), press.await())
            assertEquals(known, store.known.value)
        }
        assertEquals(emptyList(), analytics.errors, "書き込みの失敗の記録は、読み書きの部品が済ませる")
    }

    @Test
    fun `通信中に同じ投稿を押しても何もせず、終わればまた押せる`() = storeTest {
        val first = begin { store.toggle(p) }

        assertEquals(FavoriteOutcome.Skipped, begin { store.toggle(p) }.also { answerExtraWrites() }.await())
        assertEquals(true, saved())
        assertEquals(1, repository.writes.size)

        repository.writes.first().answer.complete(AppResult.Ok(Unit))
        first.await()
        val again = begin { store.toggle(p) }
        repository.writes.last().answer.complete(AppResult.Ok(Unit))
        assertEquals(FavoriteOutcome.Done(isSaved = false), again.await())
    }

    @Test
    fun `通信中でも、別の投稿は押せる`() = storeTest {
        val first = begin { store.toggle(p) }
        val second = begin { store.toggle(q) }

        repository.writes.forEach { it.answer.complete(AppResult.Ok(Unit)) }
        assertEquals(FavoriteOutcome.Done(true), first.await())
        assertEquals(FavoriteOutcome.Done(true), second.await())
        assertEquals(listOf(p to true, q to true), repository.writes.map { it.request })
    }

    @Test
    fun `押した画面が無くなっても、結果を最後まで反映する`() = storeTest {
        seed(true)
        val press = begin { store.toggle(p) }
        press.cancel()
        assertEquals(false, saved(), "まだ通信中")

        repository.writes.single().answer.complete(AppResult.Err(AppError.Network))
        press.join()
        assertEquals(true, saved(), "失敗したので戻る")

        val again = begin { store.toggle(p) }
        assertEquals(2, repository.writes.size, "通信中の印が残っていない")
        repository.writes.last().answer.complete(AppResult.Ok(Unit))
        again.cancelAndJoin()
    }

    @Test
    fun `未ログインなら何もしない`() = storeTest {
        signedIn = null
        assertEquals(FavoriteOutcome.Skipped, store.toggle(p))
        store.refresh(listOf(p))
        assertEquals(0, repository.writes.size + repository.checks.size)
        assertEquals(emptyMap(), store.known.value)
    }

    // ── 確認（要件 2.5〜2.8）──

    @Test
    fun `確認は読めた投稿だけを変え、失敗は1回の確認で1つだけ記録する`() = storeTest {
        seed(true, q)
        val check = begin { store.refresh(listOf(p, q)) }
        repository.checks.last().answer.complete(FavoriteCheck(mapOf(p to true), AppError.Network))
        check.await()

        assertEquals(true, saved(p))
        assertEquals(true, saved(q), "読めなかった投稿は前のまま")
        assertNull(saved(PostId("OTHER")), "問い合わせていない投稿は入らない")
        assertEquals(listOf(RecordingAnalytics.LoggedError(AppError.Network, "FavoriteStateStore.refresh")), analytics.errors)
    }

    @Test
    fun `空のページでは確かめない`() = storeTest {
        store.refresh(emptyList())
        assertEquals(0, repository.checks.size)
    }

    @Test
    fun `通信中に確認の結果が届いても、押した後の表示を変えない`() = storeTest {
        val press = begin { store.toggle(p) }
        // 押した後に始めた確認（番号では負けない）が、書き込みの前の状態を返した
        seed(false)
        assertEquals(true, saved())

        repository.writes.single().answer.complete(AppResult.Ok(Unit))
        press.await()
        assertEquals(true, saved())
    }

    @Test
    fun `書き込みより前に始めた確認が成功の後に届いても、変えない`() = storeTest {
        val check = begin { store.refresh(listOf(p)) }
        val press = begin { store.toggle(p) }
        repository.writes.single().answer.complete(AppResult.Ok(Unit))
        press.await()

        repository.checks.single().answer.complete(FavoriteCheck(mapOf(p to false), null))
        check.await()
        assertEquals(true, saved())
    }

    @Test
    fun `同じ投稿の確認が2つ重なったら、届いた順によらず、後から始めた方を残す`() = storeTest {
        for (olderFirst in listOf(true, false)) {
            session.clearLocalUserData()
            repository.checks.clear()
            val older = begin { store.refresh(listOf(p)) }
            val newer = begin { store.refresh(listOf(p)) }
            val answers = listOf(
                older to { repository.checks[0].answer.complete(FavoriteCheck(mapOf(p to false), null)) },
                newer to { repository.checks[1].answer.complete(FavoriteCheck(mapOf(p to true), null)) },
            )
            for ((check, answer) in if (olderFirst) answers else answers.reversed()) {
                answer()
                check.await()
            }
            assertEquals(true, saved(), "古い方が先に届く: $olderFirst")
        }
    }

    @Test
    fun `一覧で見た投稿は保存済みになり、読み始めた後に外した投稿と通信中の投稿は変えない`() = storeTest {
        val mark = store.mark()
        seed(false, q)
        store.confirmSaved(listOf(p, q), mark)
        assertEquals(true, saved(p))
        assertEquals(false, saved(q), "読み始めた後に確かめた状態の方が新しい")

        val press = begin { store.toggle(p) }
        store.confirmSaved(listOf(p), store.mark())
        assertEquals(false, saved(p), "通信中は変えない")
        repository.writes.single().answer.complete(AppResult.Ok(Unit))
        assertEquals(FavoriteOutcome.Done(isSaved = false), press.await())
    }

    // ── ログアウト（要件 7.10・7.11）──

    @Test
    fun `ログアウトで全部捨て、前の人の結果は、同じ人が入り直しても反映しない`() = storeTest {
        for (next in listOf(null, Uid("ME"), Uid("OTHER"))) {
            signedIn = Uid("ME")
            repository.writes.clear()
            repository.checks.clear()
            analytics.errors.clear()
            val press = begin { store.toggle(p) }
            val check = begin { store.refresh(listOf(q)) }

            session.clearLocalUserData()
            signedIn = next
            assertTrue(store.known.value.isEmpty())

            repository.writes.single().answer.complete(AppResult.Err(AppError.Network))
            repository.checks.single().answer.complete(FavoriteCheck(mapOf(q to true), AppError.Network))
            assertEquals(FavoriteOutcome.Stale, press.await(), "次の人: $next")
            check.await()
            assertTrue(store.known.value.isEmpty(), "次の人: $next")
            assertEquals(emptyList(), analytics.errors)
        }
    }

    @Test
    fun `ログアウトの後に同じ投稿を押した人の通信中の印を、前の人の結果が外さない`() = storeTest {
        val before = begin { store.toggle(p) }
        session.clearLocalUserData()
        val after = begin { store.toggle(p) }

        repository.writes[0].answer.complete(AppResult.Err(AppError.Network))
        before.await()
        assertEquals(true, saved())
        assertEquals(FavoriteOutcome.Skipped, begin { store.toggle(p) }.also { answerExtraWrites(kept = 2) }.await())

        repository.writes[1].answer.complete(AppResult.Ok(Unit))
        assertEquals(FavoriteOutcome.Done(true), after.await())
    }

    /** 断られるはずの押下が送られていたら返事を返す（わざと壊したときに、待ち続けずに赤にするため）。 */
    private fun answerExtraWrites(kept: Int = 1) = repository.writes.drop(kept).forEach { it.answer.complete(AppResult.Ok(Unit)) }

    // ── 読んだページごとの確認の口（要件 2.3・2.4・7.6）──

    @Test
    fun `有効なら渡した投稿だけを1回確かめる`() = storeTest {
        val shown = begin { favoriteShownPosts(isEnabled = { true }, states = { store }).onShown(listOf(p, q)) }
        repository.checks.single().answer.complete(FavoriteCheck(emptyMap(), null))
        shown.await()
        assertEquals(listOf(listOf(p, q)), repository.checks.map { it.request })
    }

    @Test
    fun `無効なビルドでは、状態の置き場を作らず、何も読まない`() = storeTest {
        var created = false
        val shown = begin {
            favoriteShownPosts(isEnabled = { false }) {
                created = true
                store
            }.onShown(listOf(p))
        }
        repository.checks.forEach { it.answer.complete(FavoriteCheck(emptyMap(), null)) }
        shown.await()
        assertFalse(created)
        assertEquals(0, repository.checks.size)
    }

    private companion object {
        const val TIMEOUT_MILLIS = 10_000L
    }
}
