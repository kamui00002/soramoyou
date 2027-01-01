// ⭐️ お気に入りの読み書きが、リポジトリの rules を通る（断られる）ことと、別の端末に割り込まれたときの動きを確かめる結合テスト（Kiro android-favorites 3.1・3.2）
package com.yoshidometoru.soramoyou.integration

import android.util.Log
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.TxScope
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteRepository
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく。
 *
 * 書くのはアプリの部品、結果を確かめるのは管理者の口（[EmulatorBackend]）。
 * 分かるのはエミュレータの返事まで。本番のサーバーと本番のルールが同じ返事をするかは、このテストでは分からない。
 */
@RunWith(AndroidJUnit4::class)
class FavoriteEmulatorTest {

    private val container: AppContainer =
        ApplicationProvider.getApplicationContext<SoramoyouApplication>().container

    private val post = PostId("POST")

    @Before
    fun resetEmulator() = runBlocking {
        container.authRepository.signOut()
        EmulatorBackend.reset()
        EmulatorBackend.resetAuth()
    }

    @After
    fun signOut() = runBlocking {
        container.authRepository.signOut()
        Unit
    }

    // ── 3.1 読み書き ──

    @Test
    fun 保存は2項目だけの文書を作り_時計が進んでからもう一度保存しても日時が変わらない() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(Unit), repository(at = T1).setFavorite(post, desired = true))
        val created = requireNotNull(favorite(me)) { "お気に入りが作られていない" }
        assertEquals(setOf("postId", "createdAt"), created.keys().asSequence().toSet())
        assertEquals("POST", created.optJSONObject("postId")?.optString("stringValue"))
        assertEquals(T1, savedAt(me))

        assertEquals(AppResult.Ok(Unit), repository(at = T2).setFavorite(post, desired = true))
        assertEquals("保存した日時は最初のまま", T1, savedAt(me))
        assertEquals(mapOf(post to true), repository().check(listOf(post)).saved)

        // 対：いったん外してから保存し直すと、新しい日時になる（時計は本当に進んでいる）
        assertEquals(AppResult.Ok(Unit), repository(at = T2).setFavorite(post, desired = false))
        assertNull(favorite(me))
        assertEquals(mapOf(post to false), repository().check(listOf(post)).saved)
        assertEquals(AppResult.Ok(Unit), repository(at = T2).setFavorite(post, desired = true))
        assertEquals(T2, savedAt(me))
    }

    @Test
    fun iOS版の形で置いた31件を_新しい順に2ページで読める() = runBlocking {
        val me = createAccount()
        val ids = (0 until 31).map { "p-%02d".format(it) }
        EmulatorBackend.seedMany(favorites(me), ids.mapIndexed { i, id -> id to favoriteJson(id, "2026-10-14T00:%02d:00Z".format(59 - i)) })

        val first = repository().page(after = null).ok()
        assertEquals(ids.take(30), first.postIds.map { it.value })
        assertEquals(false, first.reachedEnd)
        val second = repository().page(after = first.next).ok()
        assertEquals(ids.drop(30), second.postIds.map { it.value })
        assertEquals(true, second.reachedEnd)
    }

    @Test
    fun 退会の区間の中では保存も解除も断られて何も書かれず_区間の外では通る() = runBlocking {
        val me = createAccount()
        seed(me, "SAVED")
        val operations = listOf(post to true, PostId("SAVED") to false)

        container.firestoreWriteGateway.exclusively(WriteCapability.ACCOUNT_DELETE) {
            for ((id, desired) in operations) assertEquals(AppResult.Err(AppError.PermissionDenied), repository().setFavorite(id, desired))
        }
        assertEquals(listOf("SAVED"), favoriteIds(me))

        for ((id, desired) in operations) assertEquals(AppResult.Ok(Unit), repository().setFavorite(id, desired))
        assertEquals(listOf("POST"), favoriteIds(me))
    }

    @Test
    fun アプリで保存した物もiOS版の形の物も_退会で全て消え_他人の物は残る() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(Unit), container.accountBootstrapper.bootstrap(me, EMAIL))
        assertEquals(AppResult.Ok(Unit), repository().setFavorite(post, desired = true))
        seed(me, "FROM-IOS")
        seed(OTHER, "FROM-IOS")
        assertEquals(setOf("POST", "FROM-IOS"), favoriteIds(me).toSet())

        assertEquals(AppResult.Ok(Unit), container.accountDeletionService.delete(PASSWORD))

        assertEquals(emptyList<String>(), favoriteIds(me))
        assertEquals(listOf("FROM-IOS"), favoriteIds(OTHER))
    }

    // ── 3.2 読んだ直後の割り込み ──

    @Test
    fun 保存の途中で別の端末が先に保存しても成功になる() = runBlocking { assertSettled(race(desired = true, everyAttempt = false)) }

    @Test
    fun 解除の途中で別の端末が先に外しても成功になる() = runBlocking { assertSettled(race(desired = false, everyAttempt = false)) }

    @Test
    fun 保存の途中でやり直すたびに先に保存されても成功になる() = runBlocking { assertSettled(race(desired = true, everyAttempt = true)) }

    @Test
    fun 解除の途中でやり直すたびに先に外されても成功になる() = runBlocking { assertSettled(race(desired = false, everyAttempt = true)) }

    /** 読み直しが要る場面があるかを見るだけの記録（結果は Logcat の [LOG_TAG]）。文書が望む状態であることだけを確かめる。 */
    @Test
    fun 読み直しができないときの結果を記録する() = runBlocking {
        for (desired in listOf(true, false)) {
            for (everyAttempt in listOf(false, true)) {
                resetEmulator()
                val race = race(desired, everyAttempt, rereadWorks = false)
                assertEquals("$race", desired, race.remains)
            }
        }
    }

    private fun assertSettled(race: Race) {
        assertEquals("割り込む前は望む状態と逆。$race", !race.desired, race.seen.first())
        assertTrue("割り込みが入った。$race", race.injections >= 1)
        assertEquals("$race", AppResult.Ok(Unit), race.result)
        assertEquals("$race", race.desired, race.remains)
        assertEquals("失敗の記録は無い。$race", emptyList<String>(), race.recorded)
    }

    /** 割り込みの記録。[seen] は、トランザクションの中身が動くたびに読めた文書の有無（要素の数＝動いた回数）。 */
    private data class Race(
        val desired: Boolean,
        val everyAttempt: Boolean,
        val rereadWorks: Boolean,
        val seen: List<Boolean>,
        val injections: Int,
        val gatewayResult: AppResult<*>?,
        val rereads: Int,
        val result: AppResult<Unit>,
        val remains: Boolean,
        val recorded: List<String>,
    )

    /**
     * 望む状態 [desired] と逆の状態から始め、文書を読んだ直後に、管理者の口で望む状態にする（＝別の端末が先に終えた）。
     * [everyAttempt] なら、SDK がやり直すたびに、読む前に逆の状態へ戻してからもう一度割り込む。
     */
    private suspend fun race(desired: Boolean, everyAttempt: Boolean, rereadWorks: Boolean = true): Race {
        val me = createAccount()
        fun put(present: Boolean) = if (present) seed(me, post.value) else EmulatorBackend.remove(favorites(me), post.value)
        if (!desired) put(true)

        val seen = mutableListOf<Boolean>()
        var injections = 0
        val gateway = RacingGateway(
            delegate = container.firestoreWriteGateway,
            beforeRead = { if (everyAttempt && seen.isNotEmpty()) put(!desired) },
            afterRead = { document ->
                seen += document != null
                if (seen.size == 1 || everyAttempt) {
                    put(desired)
                    check((favorite(me) != null) == desired) { "割り込みが入っていない" }
                    injections++
                }
            },
        )
        val reader = CountingReader(container.firestoreReader, works = rereadWorks)
        val recorded = mutableListOf<String>()
        val analytics = object : AnalyticsFacade by container.analytics {
            override fun logError(error: AppError, context: String) {
                recorded += "$context: $error"
            }
        }

        // 待ち続けたら、ここで失敗にする
        val result = withTimeout(RACE_TIMEOUT_MS) { repository(gateway, reader, analytics).setFavorite(post, desired) }
        val race = Race(
            desired, everyAttempt, rereadWorks, seen.toList(), injections, gateway.result, reader.gets, result, favorite(me) != null, recorded.toList(),
        )
        Log.i(LOG_TAG, "$race")
        return race
    }

    /** 本番の入口を包み、トランザクションの中の読み取りの前後に割り込む口を付けたもの。 */
    private class RacingGateway(
        private val delegate: FirestoreWriteGateway,
        private val beforeRead: () -> Unit,
        private val afterRead: (RawDocument?) -> Unit,
    ) : FirestoreWriteGateway by delegate {
        var result: AppResult<*>? = null

        override suspend fun <T> transaction(cap: WriteCapability, block: suspend TxScope.() -> T): AppResult<T> =
            delegate.transaction(cap) { RacingScope(this).block() }.also { result = it }

        private inner class RacingScope(private val tx: TxScope) : TxScope by tx {
            override suspend fun get(ref: DocRef): RawDocument? {
                beforeRead()
                return tx.get(ref).also(afterRead)
            }
        }
    }

    /** 読み直しの回数を数える読み取りの入口。[works] が false なら、読み直しは必ず失敗する。 */
    private class CountingReader(private val delegate: FirestoreReader, private val works: Boolean) : FirestoreReader by delegate {
        var gets = 0

        override suspend fun get(ref: DocRef, source: ReadSource): AppResult<RawDocument?> {
            gets++
            return if (works) delegate.get(ref, source) else AppResult.Err(AppError.Unknown("rereadDisabled"))
        }
    }

    // ── 下ごしらえ ──

    private fun repository(
        gateway: FirestoreWriteGateway = container.firestoreWriteGateway,
        reader: FirestoreReader = container.firestoreReader,
        analytics: AnalyticsFacade = container.analytics,
        at: Instant = T1,
    ) = DefaultFavoriteRepository(
        gateway = gateway,
        reader = reader,
        postReader = container.postDocumentReader,
        analytics = analytics,
        currentUid = container.currentUid,
        isOnline = { true },
        reportUnreadable = { error("読めないお気に入りがある: $it") },
        clock = Clock.fixed(at, ZoneOffset.UTC),
    )

    private suspend fun createAccount(): Uid = container.authRepository.createEmailAccount(EMAIL, PASSWORD).ok()

    private fun <T> AppResult<T>.ok(): T = (this as? AppResult.Ok)?.value ?: error("成功のはずが $this")

    private fun favorites(uid: Uid) = "users/${uid.value}/favorites"

    private fun favorite(uid: Uid): JSONObject? = EmulatorBackend.readFields(favorites(uid), post.value)

    private fun savedAt(uid: Uid): Instant? =
        favorite(uid)?.optJSONObject("createdAt")?.optString("timestampValue")?.let(Instant::parse)

    private fun favoriteIds(uid: Uid): List<String> = EmulatorBackend.listDocuments(favorites(uid)).map { it.first }

    /** iOS 版が書くのと同じ、2 項目の文書を置く。 */
    private fun seed(uid: Uid, id: String) = EmulatorBackend.seedMany(favorites(uid), listOf(id to favoriteJson(id, "2026-10-14T00:00:00Z")))

    private fun favoriteJson(id: String, createdAt: String) = """"postId":{"stringValue":"$id"},"createdAt":{"timestampValue":"$createdAt"}"""

    private companion object {
        const val LOG_TAG = "FavoriteRace"
        const val EMAIL = "favorite@example.com"
        const val PASSWORD = "pass1234"
        const val RACE_TIMEOUT_MS = 60_000L
        val T1: Instant = Instant.parse("2026-12-29T05:00:00Z")
        val T2: Instant = Instant.parse("2026-12-29T06:00:00Z")
        val OTHER = Uid("other-user")
    }
}
