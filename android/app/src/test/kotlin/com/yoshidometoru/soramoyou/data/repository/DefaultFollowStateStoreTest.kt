// ⭐️ 全画面で共有するフォローの状態の規則の単体テスト（Android のフォロー。要件 1.7〜1.13・4.6・7.7・8.9）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowPage
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor
import com.yoshidometoru.soramoyou.platform.SessionManager
import com.yoshidometoru.soramoyou.platform.SessionScopedState
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield

/** 読み取りと書き込みの終わる時刻を [FakeFollowRepository] で止めておき、前後の入れ違いを作って確かめる。 */
class DefaultFollowStateStoreTest {

    private val a = Uid("A")
    private val b = Uid("B")
    private val repository = FakeFollowRepository()
    private val sessionManager = CapturingSessionManager()
    private val blockedUsers = BlockedUsers()
    private var signedIn: Uid? = Uid("ME")

    /** ブロックの知らせと人数の知らせを集めるスコープ。Unconfined なので、流した行が終わった時点で届いている。 */
    private val scope = CoroutineScope(Dispatchers.Unconfined + Job())
    private val edits = FollowEdits()
    private val store = DefaultFollowStateStore(repository, { signedIn }, blockedUsers, sessionManager, scope, edits)
    private val changes = mutableListOf<FollowChange>()

    init {
        scope.launch { store.changes.collect { changes += it } }
    }

    @AfterTest
    fun tearDown() {
        scope.cancel()
    }

    private class CapturingSessionManager : SessionManager {
        val states = mutableListOf<SessionScopedState>()
        override fun register(state: SessionScopedState) {
            states += state
        }
        override suspend fun clearLocalUserData() = states.forEach { it.clearOnSignOut() }
    }

    /** 呼ばれた読み取りと書き込みを、テストが complete するまで止めておく偽物。 */
    private class FakeFollowRepository : FollowRepository {
        val reads = mutableListOf<CompletableDeferred<AppResult<Boolean>>>()
        val writes = mutableListOf<CompletableDeferred<AppResult<FollowWrite>>>()
        val writeCalls = mutableListOf<Pair<Uid, Boolean>>()

        override suspend fun isFollowing(target: Uid): AppResult<Boolean> =
            CompletableDeferred<AppResult<Boolean>>().also { reads += it }.await()

        override suspend fun setFollowing(target: Uid, desired: Boolean): AppResult<FollowWrite> {
            writeCalls += target to desired
            return CompletableDeferred<AppResult<FollowWrite>>().also { writes += it }.await()
        }

        override suspend fun removeFollower(follower: Uid): AppResult<FollowWrite> = error("このテストでは使わない")
        override suspend fun page(kind: FollowListKind, owner: Uid, after: RawCursor?): AppResult<FollowPage> = error("このテストでは使わない")
        override suspend fun ownFollowing(): AppResult<Set<Uid>> = error("このテストでは使わない")
    }

    /**
     * [block] を流し、終わりに待ちを全て外す。書き込みの待ちは取り消せない（NonCancellable）ので、確かめが途中で失敗したときに
     * 外さないと、赤でなく止まりになる。
     */
    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        try {
            block()
        } finally {
            repository.reads.forEach { it.complete(AppResult.Err(AppError.Network)) }
            repository.writes.forEach { it.complete(AppResult.Err(AppError.Network)) }
        }
    }

    /** [block] を、最初に中断するところまで今すぐ進める。 */
    private fun <T> CoroutineScope.start(block: suspend () -> T): Deferred<T> = async(start = CoroutineStart.UNDISPATCHED) { block() }

    private suspend fun <T> Deferred<T>.finish(): T = withTimeout(5.seconds) { await() }

    private fun state(uid: Uid): Boolean? = store.exact.value[uid]?.isFollowing

    /** [uid] の状態を、読み取りで [isFollowing] にしておく。 */
    private suspend fun CoroutineScope.known(uid: Uid, isFollowing: Boolean) {
        val load = start { store.load(uid) }
        repository.reads.last().complete(AppResult.Ok(isFollowing))
        load.finish()
    }

    // ── 押したとき ──

    @Test
    fun `結果が出るまで状態を変えず通信中の印だけを出し、書けたら状態と人数を1回動かす`() = test {
        for ((desired, delta) in listOf(true to 1, false to -1)) {
            known(a, !desired)
            changes.clear()

            val write = start { store.setFollowing(a, desired) }
            assertEquals(!desired, state(a), "結果の前に状態が変わった")
            assertEquals(setOf(a), store.inFlight.value)
            assertTrue(changes.isEmpty())

            repository.writes.last().complete(AppResult.Ok(FollowWrite.CHANGED))
            assertEquals(FollowWriteOutcome.Done(FollowWrite.CHANGED), write.finish())
            assertEquals(desired, state(a))
            assertEquals(emptySet(), store.inFlight.value)
            assertEquals(listOf(FollowChange(a, delta)), changes)
        }
        assertEquals(listOf(a to true, a to false), repository.writeCalls)
    }

    @Test
    fun `何も書かなかった成功でも状態は望む向きに直し、人数は動かさない`() = test {
        known(a, false)
        val write = start { store.setFollowing(a, true) }
        repository.writes.last().complete(AppResult.Ok(FollowWrite.UNCHANGED))

        assertEquals(FollowWriteOutcome.Done(FollowWrite.UNCHANGED), write.finish())
        assertEquals(true, state(a))
        assertTrue(changes.isEmpty())
    }

    @Test
    fun `フォローを変えた回数は、成功（何も書かなかった成功も）で1つ進み、失敗では進まない`() = test {
        val results = listOf(
            AppResult.Ok(FollowWrite.CHANGED) to 1L,
            AppResult.Ok(FollowWrite.UNCHANGED) to 2L,
            AppResult.Err(AppError.Network) to 2L,
        )
        for ((result, expected) in results) {
            val write = start { store.setFollowing(a, true) }
            repository.writes.last().complete(result)
            write.finish()
            assertEquals(expected, edits.revision.value, "$result")
        }
    }

    @Test
    fun `失敗したら通信中の印だけを消し、状態も人数も動かさない`() = test {
        known(a, false)
        val before = store.exact.value
        val write = start { store.setFollowing(a, true) }
        repository.writes.last().complete(AppResult.Err(AppError.Network))

        assertEquals(FollowWriteOutcome.Failed(AppError.Network), write.finish())
        assertEquals(before, store.exact.value)
        assertEquals(emptySet(), store.inFlight.value)
        assertTrue(changes.isEmpty())
    }

    @Test
    fun `同じ相手の通信中の2回目と未ログインは何もせず、別の相手は並べて押せる`() = test {
        val first = start { store.setFollowing(a, true) }
        assertEquals(FollowWriteOutcome.Skipped, start { store.setFollowing(a, false) }.finish())
        val other = start { store.setFollowing(b, true) }
        assertEquals(setOf(a, b), store.inFlight.value)

        repository.writes[0].complete(AppResult.Ok(FollowWrite.CHANGED))
        first.finish()
        assertEquals(setOf(b), store.inFlight.value, "別の相手の印まで消えた")
        repository.writes[1].complete(AppResult.Ok(FollowWrite.CHANGED))
        other.finish()

        signedIn = null
        assertEquals(FollowWriteOutcome.Skipped, start { store.setFollowing(a, false) }.finish())
        assertEquals(listOf(a to true, b to true), repository.writeCalls)
        assertEquals(emptySet(), store.inFlight.value)
    }

    @Test
    fun `画面を離れても、書き込みの結果を状態と人数に反映して通信中の印を消す`() = test {
        val write = start { store.setFollowing(a, true) }
        write.cancel()
        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        withTimeout(5.seconds) { write.join() }

        assertEquals(true, state(a))
        assertEquals(listOf(FollowChange(a, 1)), changes)
        assertEquals(emptySet(), store.inFlight.value)
    }

    @Test
    fun `書き込みが例外で抜けても、通信中の印は残らない`() = test {
        // async は例外を親へも伝えるので、別のスコープで流す
        val write = scope.async { store.setFollowing(a, true) }
        repository.writes.single().completeExceptionally(IllegalStateException("x"))
        assertFailsWith<IllegalStateException> { write.finish() }

        assertEquals(emptySet(), store.inFlight.value)
        assertEquals(null, state(a))
    }

    // ── 読み取り ──

    @Test
    fun `読めたら状態に入れ、読めなければ入れずに失敗を返す`() = test {
        val failed = start { store.load(a) }
        repository.reads.last().complete(AppResult.Err(AppError.Network))
        assertEquals(AppResult.Err(AppError.Network), failed.finish())
        assertEquals(null, state(a))

        for (value in listOf(true, false)) {
            val load = start { store.load(a) }
            repository.reads.last().complete(AppResult.Ok(value))
            assertEquals(AppResult.Ok(value), load.finish())
            assertEquals(value, state(a))
        }
    }

    @Test
    fun `書き込みより前に始めた読み取りが後から届いても、書いた結果を消さない`() = test {
        val load = start { store.load(a) }
        val write = start { store.setFollowing(a, true) }
        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        write.finish()
        repository.reads.single().complete(AppResult.Ok(false))
        load.finish()
        assertEquals(true, state(a))
    }

    @Test
    fun `書き込みの途中に読み取りが届いても、書いた結果が後から勝つ`() = test {
        val write = start { store.setFollowing(a, true) }
        val load = start { store.load(a) }
        repository.reads.single().complete(AppResult.Ok(false))
        load.finish()
        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        write.finish()
        assertEquals(true, state(a))
    }

    @Test
    fun `別の人の状態が新しくなっても、読み取りの結果は捨てない`() = test {
        val load = start { store.load(a) }
        val firstRead = repository.reads.single()
        known(b, true)
        firstRead.complete(AppResult.Ok(true))
        load.finish()
        assertEquals(true, state(a))
    }

    @Test
    fun `番号は、覚える前に確かめた状態なら以下、後に確かめた状態なら大きい`() = test {
        known(a, true)
        val mark = store.mark()
        known(b, true)
        assertTrue(store.exact.value.getValue(a).revision <= mark)
        assertTrue(store.exact.value.getValue(b).revision > mark)
    }

    // ── ブロックの知らせ ──

    @Test
    fun `ブロックした人は未フォローになり、ブロックの前に始めた読み取りでは戻らない`() = test {
        known(a, true)
        known(b, true)
        val load = start { store.load(a) }
        blockedUsers.notify(a)
        assertEquals(false, state(a))
        repository.reads.last().complete(AppResult.Ok(true))
        load.finish()

        assertEquals(false, state(a))
        assertEquals(true, state(b), "ほかの人は変わらない")
    }

    @Test
    fun `書き込みの途中でブロックしたら、フォローが後から書けてもフォロー中へ戻さない`() = test {
        val write = start { store.setFollowing(a, true) }
        blockedUsers.notify(a)
        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        write.finish()
        assertEquals(false, state(a))
        assertTrue(changes.isEmpty(), "サーバーが消すフォローで人数を動かした")
        assertEquals(emptySet(), store.inFlight.value)

        // 解除した後は、また押せる（途中のブロックを覚え続けない）
        val again = start { store.setFollowing(a, true) }
        repository.writes.last().complete(AppResult.Ok(FollowWrite.CHANGED))
        again.finish()
        assertEquals(true, state(a))
    }

    @Test
    fun `書き込みが終わった後のブロックでも未フォローになる`() = test {
        val write = start { store.setFollowing(a, true) }
        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        write.finish()
        blockedUsers.notify(a)
        assertEquals(false, state(a))
    }

    @Test
    fun `ブロックを送っている間は、その相手だけ書かず、送り終われば書ける`() = test {
        val first = CompletableDeferred<Unit>()
        val second = CompletableDeferred<Unit>()
        val sending = listOf(first, second).map { done -> start { runCatching { blockedUsers.whileBlocking(a) { done.await() } } } }

        assertEquals(FollowWriteOutcome.Skipped, start { store.setFollowing(a, true) }.finish())
        assertTrue(store.inFlight.value.isEmpty())
        start { store.setFollowing(b, true) }
        assertEquals(listOf(b to true), repository.writeCalls)

        // 同じ相手へ 2 つ送っているとき、先に終わった方が残りの印を消さない
        first.complete(Unit)
        sending[0].finish()
        assertEquals(FollowWriteOutcome.Skipped, start { store.setFollowing(a, true) }.finish())

        // 例外で終わっても印は残らない
        second.completeExceptionally(IllegalStateException("送信の失敗"))
        assertTrue(sending[1].finish().isFailure)
        start { store.setFollowing(a, true) }
        assertEquals(listOf(b to true, a to true), repository.writeCalls)
    }

    @Test
    fun `フォローの通信中に始めたブロックは、フォローが終わるのを待ってから送る`() = test {
        for (result in listOf<AppResult<FollowWrite>?>(AppResult.Ok(FollowWrite.CHANGED), AppResult.Err(AppError.Network), null)) {
            val follow = start { runCatching { store.setFollowing(a, true) } }
            var sent = false
            val block = start {
                blockedUsers.whileBlocking(a) {
                    sent = true
                    blockedUsers.notify(a)
                }
            }
            assertFalse(sent, "フォローの通信中に送った: $result")
            // ほかの人へのブロックは待たない
            var other = false
            start { blockedUsers.whileBlocking(b) { other = true } }.finish()
            assertTrue(other)

            val write = repository.writes.last()
            if (result == null) write.completeExceptionally(IllegalStateException("書き込みの例外")) else write.complete(result)
            follow.finish()
            block.finish()
            assertTrue(sent, "フォローが終わっても送らない: $result")
            assertEquals(false, state(a))
        }
    }

    @Test
    fun `フォローを待っているブロックは、ログアウトしても先に送らず、待つ間の新しいフォローも始めない`() = test {
        val follow = start { store.setFollowing(a, true) }
        var sent = false
        val block = start { blockedUsers.whileBlocking(a) { sent = true } }
        assertNull(blockedUsers.startFollow(a))

        blockedUsers.clearOnSignOut()
        // 待っている側に順番を渡す。渡さないと、待ちが外れていてもまだ動いておらず、この確かめが必ず通る
        yield()
        assertFalse(sent)

        repository.writes.single().complete(AppResult.Ok(FollowWrite.CHANGED))
        follow.finish()
        block.finish()
        assertTrue(sent)
    }

    // ── ログアウト ──

    @Test
    fun `ログアウトの前に送り始めたブロックは、次の人のフォローを止めない`() = test {
        val done = CompletableDeferred<Unit>()
        val old = start { blockedUsers.whileBlocking(a) { done.await() } }
        assertTrue(blockedUsers.isBlocking(a))

        blockedUsers.clearOnSignOut()

        assertFalse(blockedUsers.isBlocking(a))
        signedIn = Uid("NEXT")
        start { store.setFollowing(a, true) }
        assertEquals(listOf(a to true), repository.writeCalls)
        done.complete(Unit)
        old.finish()
        assertFalse(blockedUsers.isBlocking(a))
    }

    @Test
    fun `ログアウトで全て捨て、番号は戻さない`() = test {
        known(a, true)
        start { store.setFollowing(b, true) }
        val mark = store.mark()

        sessionManager.clearLocalUserData()

        assertEquals(listOf<SessionScopedState>(store), sessionManager.states)
        assertTrue(store.exact.value.isEmpty())
        assertTrue(store.inFlight.value.isEmpty())
        assertTrue(store.mark() >= mark)

        signedIn = null
        blockedUsers.notify(a)
        assertTrue(store.exact.value.isEmpty(), "ログアウトの後に、前の人のブロックが入った")
    }

    @Test
    fun `ログアウトの前に始めた読み取りは、終わっても書き戻さない`() = test {
        val load = start { store.load(a) }
        sessionManager.clearLocalUserData()
        repository.reads.single().complete(AppResult.Ok(true))
        load.finish()
        assertTrue(store.exact.value.isEmpty())
    }

    @Test
    fun `ログアウトの前に始めた書き込みは、終わっても書き戻さず、次の人の通信中の印も消さない`() = test {
        val old = start { store.setFollowing(a, true) }
        sessionManager.clearLocalUserData()
        signedIn = Uid("NEXT")
        val next = start { store.setFollowing(a, true) }
        assertEquals(2, repository.writeCalls.size, "前の人の印で、次の人が押せない")

        repository.writes[0].complete(AppResult.Ok(FollowWrite.CHANGED))
        old.finish()
        assertTrue(store.exact.value.isEmpty())
        assertTrue(changes.isEmpty())
        assertEquals(setOf(a), store.inFlight.value)

        repository.writes[1].complete(AppResult.Ok(FollowWrite.CHANGED))
        next.finish()
        assertEquals(true, state(a))
    }
}
