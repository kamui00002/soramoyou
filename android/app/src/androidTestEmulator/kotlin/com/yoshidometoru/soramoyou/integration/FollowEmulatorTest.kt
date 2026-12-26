// ⭐️ フォローとタグのフォローの読み書きが、リポジトリの rules を通る（断られる）ことと、別の端末に割り込まれたときの動きを確かめる結合テスト（Kiro android-follow 4.1〜4.3）
package com.yoshidometoru.soramoyou.integration

import android.util.Log
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowWrite
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.remote.write.FirestoreWriteGateway
import com.yoshidometoru.soramoyou.data.remote.write.TxScope
import com.yoshidometoru.soramoyou.data.repository.DefaultFollowRepository
import com.yoshidometoru.soramoyou.data.repository.TagFollowWrite
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく（Cloud Functions は動かないので、人数の数え直しは起きない）。
 *
 * 書くのはアプリの部品（[AppContainer.followRepository]・[AppContainer.tagFollowRepository]）、結果を確かめるのは管理者の口（[EmulatorBackend]）。
 * 分かるのはエミュレータの返事まで。本番のサーバーが同じ返事をするかは、このテストでは分からない。
 */
@RunWith(AndroidJUnit4::class)
class FollowEmulatorTest {

    private val container: AppContainer =
        ApplicationProvider.getApplicationContext<SoramoyouApplication>().container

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

    // ── 4.1 フォロー・解除・フォロワー削除 ──

    @Test
    fun フォローは3項目だけの文書を作り_もう一度求めても文書が変わらない() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(false), container.followRepository.isFollowing(OTHER))

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), container.followRepository.setFollowing(OTHER, desired = true))

        val created = requireNotNull(followFields(me, OTHER)) { "フォロー文書が作られていない" }
        assertEquals(setOf("followerId", "followeeId", "createdAt"), created.keys().asSequence().toSet())
        assertEquals(me.value, created.str("followerId"))
        assertEquals(OTHER.value, created.str("followeeId"))
        assertTrue("createdAt は日時", created.optJSONObject("createdAt")?.has("timestampValue") == true)
        assertEquals("文書は 1 件だけ", 1, EmulatorBackend.listDocuments(FOLLOWS).size)
        assertEquals(AppResult.Ok(true), container.followRepository.isFollowing(OTHER))

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), container.followRepository.setFollowing(OTHER, desired = true))
        assertEquals("書き直さない（createdAt も同じ）", canonical(created), canonical(followFields(me, OTHER)))
    }

    @Test
    fun 解除は自分から相手への文書だけを消し_もう一度求めても失敗しない() = runBlocking {
        val me = createAccount()
        seedFollow(me, OTHER)
        seedFollow(OTHER, me)

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), container.followRepository.setFollowing(OTHER, desired = false))
        assertNull(followFields(me, OTHER))
        assertNotNull("相手から自分へのフォローは残る", followFields(OTHER, me))

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), container.followRepository.setFollowing(OTHER, desired = false))
    }

    @Test
    fun フォロワー削除は相手から自分への文書だけを消し_もう一度求めても失敗しない() = runBlocking {
        val me = createAccount()
        seedFollow(me, OTHER)
        seedFollow(OTHER, me)

        assertEquals(AppResult.Ok(FollowWrite.CHANGED), container.followRepository.removeFollower(OTHER))
        assertNull(followFields(OTHER, me))
        assertNotNull("自分から相手へのフォローは残る", followFields(me, OTHER))

        assertEquals(AppResult.Ok(FollowWrite.UNCHANGED), container.followRepository.removeFollower(OTHER))
    }

    @Test
    fun 相手にブロックされていると権限の拒否で文書ができず_ブロックが無ければ同じ操作が通る() = runBlocking {
        val me = createAccount()
        seedUser(OTHER, blocked = listOf(me.value))

        assertEquals(AppResult.Err(AppError.PermissionDenied), container.followRepository.setFollowing(OTHER, desired = true))
        assertNull(followFields(me, OTHER))

        // 対：違うのは、相手の users の blockedUserIds だけ
        EmulatorBackend.remove("users", OTHER.value)
        seedUser(OTHER, blocked = listOf("someone-else"))
        assertEquals(AppResult.Ok(FollowWrite.CHANGED), container.followRepository.setFollowing(OTHER, desired = true))
        assertNotNull(followFields(me, OTHER))
    }

    // ── 4.1 一覧 ──

    @Test
    fun フォロワーとフォロー中の一覧は_新しい順に30件ずつ続きまで読める() = runBlocking {
        val me = createAccount()
        // 新しい順に 00, 01, …, 34。向きを取り違えると混ざるように、2 つの向きで違う人を使う
        val followers = (0 until 35).map { Uid("fan-%02d".format(it)) }
        val following = (0 until 35).map { Uid("star-%02d".format(it)) }
        EmulatorBackend.seedMany(FOLLOWS, followers.mapIndexed { i, fan -> followId(fan, me) to followJson(fan, me, minute = 59 - i) })
        EmulatorBackend.seedMany(FOLLOWS, following.mapIndexed { i, star -> followId(me, star) to followJson(me, star, minute = 59 - i) })

        for ((kind, expected) in listOf(FollowListKind.FOLLOWERS to followers, FollowListKind.FOLLOWING to following)) {
            val first = container.followRepository.page(kind, me, after = null).ok()
            assertEquals("$kind の 1 ページ目", expected.take(30), first.rows.map { it.uid })
            assertEquals(false, first.reachedEnd)

            val second = container.followRepository.page(kind, me, after = first.next).ok()
            assertEquals("$kind の 2 ページ目", expected.drop(30), second.rows.map { it.uid })
            assertEquals(true, second.reachedEnd)
        }
        assertEquals(following.toSet(), container.followRepository.ownFollowing().ok())
    }

    // ── 4.1 タグ ──

    @Test
    fun タグのフォローと解除は_followedTagsと更新日時しか変えない() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(Unit), container.accountBootstrapper.bootstrap(me, EMAIL))
        val before = requireNotNull(EmulatorBackend.readFields("users", me.value))
        assertEquals(AppResult.Ok(false), container.tagFollowRepository.isFollowing(TAG))

        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), container.tagFollowRepository.setFollowing(TAG, desired = true))
        val followed = requireNotNull(EmulatorBackend.readFields("users", me.value))
        assertEquals("空白・大文字を変えずに足す", listOf(TAG), tagsOf(followed))
        assertEquals(withoutTagFields(before), withoutTagFields(followed))
        assertEquals(AppResult.Ok(true), container.tagFollowRepository.isFollowing(TAG))

        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), container.tagFollowRepository.setFollowing(TAG, desired = true))
        assertEquals(
            "含まれているタグのフォローは何も書かない（更新日時も同じ）",
            canonical(followed), canonical(EmulatorBackend.readFields("users", me.value)),
        )

        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), container.tagFollowRepository.setFollowing("夕焼け", desired = true))
        assertEquals(AppResult.Ok(TagFollowWrite.UNFOLLOWED), container.tagFollowRepository.setFollowing(TAG, desired = false))
        val unfollowed = requireNotNull(EmulatorBackend.readFields("users", me.value))
        assertEquals("ほかのタグは残る", listOf("夕焼け"), tagsOf(unfollowed))
        assertEquals(withoutTagFields(before), withoutTagFields(unfollowed))
    }

    // ── 4.2 読んだ直後の割り込み ──

    @Test
    fun フォローの途中で別の端末が先に作っても_書かなかった成功になる() = runBlocking {
        assertSettledAsUnchanged(race(desired = true, everyAttempt = false))
    }

    @Test
    fun 解除の途中で別の端末が先に消しても_書かなかった成功になる() = runBlocking {
        assertSettledAsUnchanged(race(desired = false, everyAttempt = false))
    }

    @Test
    fun フォローの途中でやり直すたびに先に作られても_書かなかった成功になる() = runBlocking {
        assertSettledAsUnchanged(race(desired = true, everyAttempt = true))
    }

    @Test
    fun 解除の途中でやり直すたびに先に消されても_書かなかった成功になる() = runBlocking {
        assertSettledAsUnchanged(race(desired = false, everyAttempt = true))
    }

    /**
     * 上の 4 本の対：読み直しだけを失敗させると、フォローの 1 回だけの割り込み（SDK のやり直しで直る）のほかは失敗になる。
     * 失敗の種類はエミュレータの返事（2026-12-25 に確かめた）で、どちらも読み直しの条件（権限の拒否・原因不明）に入る。
     */
    @Test
    fun 読み直しができないと_SDKのやり直しで直る場合のほかは失敗になる() = runBlocking {
        val created = race(desired = true, everyAttempt = false, rereadWorks = false)
        assertEquals("$created", AppResult.Ok(FollowWrite.UNCHANGED), created.result)
        assertEquals("SDK が 1 回やり直した。$created", listOf(false, true), created.seen)

        resetEmulator()
        val createdEveryTime = race(desired = true, everyAttempt = true, rereadWorks = false)
        assertTrue("$createdEveryTime", (createdEveryTime.result as? AppResult.Err)?.error is AppError.Unknown)

        for (everyAttempt in listOf(false, true)) {
            resetEmulator()
            val deleted = race(desired = false, everyAttempt = everyAttempt, rereadWorks = false)
            assertEquals("$deleted", AppResult.Err(AppError.PermissionDenied), deleted.result)
            assertEquals("SDK はやり直さない。$deleted", 1, deleted.seen.size)
        }
    }

    private fun assertSettledAsUnchanged(race: Race) {
        val detail = race.toString()
        assertEquals("割り込む前に読んだ文書の有無は、望む状態と逆。$detail", !race.desired, race.seen.first())
        assertTrue("割り込みが 1 回以上入った。$detail", race.injections >= 1)
        assertEquals(detail, AppResult.Ok(FollowWrite.UNCHANGED), race.result)
        assertEquals("文書は望む状態。$detail", race.desired, race.remaining != null)
        if (race.desired) assertEquals("残ったのは割り込んだ側の文書。$detail", INJECTED_AT, race.remaining?.optJSONObject("createdAt")?.optString("timestampValue"))
        assertEquals("失敗の記録は無い。$detail", emptyList<String>(), race.recorded)
    }

    /** 割り込みの記録。[seen] は、トランザクションの中身が実行されるたびに読めた文書の有無（要素の数＝実行された回数）。 */
    private data class Race(
        val desired: Boolean,
        val everyAttempt: Boolean,
        val seen: List<Boolean>,
        val injections: Int,
        val gatewayResult: AppResult<*>?,
        val rereads: Int,
        val result: AppResult<FollowWrite>,
        val remaining: JSONObject?,
        val recorded: List<String>,
    )

    /**
     * 望む状態 [desired] と逆の状態から始め、トランザクションが文書を読んだ直後に、管理者の口で文書を望む状態にする（＝別の端末が先に終えた）。
     * [everyAttempt] なら、SDK がやり直すたびに、読む前に逆の状態へ戻してからもう一度割り込む。
     */
    private suspend fun race(desired: Boolean, everyAttempt: Boolean, rereadWorks: Boolean = true): Race {
        val me = createAccount()
        fun put(present: Boolean) = if (present) seedFollow(me, OTHER) else EmulatorBackend.remove(FOLLOWS, followId(me, OTHER))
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
                    check((followFields(me, OTHER) != null) == desired) { "割り込みが入っていない" }
                    injections++
                }
            },
        )
        val reader = CountingReader(container.firestoreReader, works = rereadWorks)
        val recorded = mutableListOf<String>()
        val repository = DefaultFollowRepository(
            gateway = gateway,
            reader = reader,
            analytics = RecordingErrors(container.analytics) { error, context -> recorded += "$context: $error" },
            currentUid = container.currentUid,
            reportUnreadable = { _, _ -> },
        )

        // 待ち続けたら、ここで失敗にする
        val result = withTimeout(RACE_TIMEOUT_MS) { repository.setFollowing(OTHER, desired) }
        val race = Race(
            desired, everyAttempt, seen.toList(), injections, gateway.result, reader.gets, result, followFields(me, OTHER), recorded.toList(),
        )
        Log.i(LOG_TAG, "rereadWorks=$rereadWorks $race")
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

    private class RecordingErrors(
        delegate: AnalyticsFacade,
        private val onError: (AppError, String) -> Unit,
    ) : AnalyticsFacade by delegate {
        override fun logError(error: AppError, context: String) = onError(error, context)
    }

    // ── 4.3 退会 ──

    @Test
    fun 退会の区間の中ではフォローとタグの操作が断られて何も書かれず_区間の外では通る() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(Unit), container.accountBootstrapper.bootstrap(me, EMAIL))
        assertEquals(AppResult.Ok(TagFollowWrite.FOLLOWED), container.tagFollowRepository.setFollowing(TAG, desired = true))
        seedFollow(me, FOLLOWED)
        seedFollow(FAN, me)
        val follows = followIds()
        val user = canonical(EmulatorBackend.readFields("users", me.value))

        val follow = container.followRepository
        val tags = container.tagFollowRepository
        val operations: List<Pair<String, suspend () -> AppResult<*>>> = listOf(
            "フォロー" to { follow.setFollowing(OTHER, desired = true) },
            "解除" to { follow.setFollowing(FOLLOWED, desired = false) },
            "フォロワー削除" to { follow.removeFollower(FAN) },
            "タグのフォロー" to { tags.setFollowing("夕焼け", desired = true) },
            "タグの解除" to { tags.setFollowing(TAG, desired = false) },
        )

        container.firestoreWriteGateway.exclusively(WriteCapability.ACCOUNT_DELETE) {
            for ((name, operation) in operations) assertEquals("区間の中の$name", AppResult.Err(AppError.PermissionDenied), operation())
        }
        assertEquals("フォロー文書は変わらない", follows, followIds())
        assertEquals("users は変わらない", user, canonical(EmulatorBackend.readFields("users", me.value)))

        // 対：区間の外では、同じ操作が全て通る
        for ((name, operation) in operations) assertTrue("区間の外の$name", operation() is AppResult.Ok)
        assertEquals(setOf(followId(me, OTHER)), followIds())
        assertEquals(listOf("夕焼け"), tagsOf(requireNotNull(EmulatorBackend.readFields("users", me.value))))
    }

    @Test
    fun アプリで作ったフォローも_退会すると両方の向きが消え_関係の無いフォローは残る() = runBlocking {
        val me = createAccount()
        assertEquals(AppResult.Ok(Unit), container.accountBootstrapper.bootstrap(me, EMAIL))
        assertEquals(AppResult.Ok(FollowWrite.CHANGED), container.followRepository.setFollowing(OTHER, desired = true))
        seedFollow(FAN, me)
        seedFollow(FAN, OTHER)
        assertEquals(setOf(followId(me, OTHER), followId(FAN, me), followId(FAN, OTHER)), followIds())

        assertEquals(AppResult.Ok(Unit), container.accountDeletionService.delete(PASSWORD))

        assertEquals(setOf(followId(FAN, OTHER)), followIds())
    }

    // ── 下ごしらえ ──

    /** 認証のアカウントだけを作る（作成で SDK はそのままログイン状態になる）。 */
    private suspend fun createAccount(): Uid = container.authRepository.createEmailAccount(EMAIL, PASSWORD).ok()

    private fun <T> AppResult<T>.ok(): T = (this as? AppResult.Ok)?.value ?: error("成功のはずが $this")

    private fun followId(follower: Uid, followee: Uid) = "${follower.value}_${followee.value}"

    private fun followFields(follower: Uid, followee: Uid): JSONObject? = EmulatorBackend.readFields(FOLLOWS, followId(follower, followee))

    private fun followIds(): Set<String> = EmulatorBackend.listDocuments(FOLLOWS).map { it.first }.toSet()

    private fun seedFollow(follower: Uid, followee: Uid) =
        EmulatorBackend.seed(FOLLOWS, followId(follower, followee), followJson(follower, followee, minute = 0))

    private fun followJson(follower: Uid, followee: Uid, minute: Int): String =
        """"followerId":{"stringValue":"${follower.value}"},"followeeId":{"stringValue":"${followee.value}"},""" +
            """"createdAt":{"timestampValue":"2026-10-14T00:%02d:00Z"}""".format(minute)

    private fun seedUser(uid: Uid, blocked: List<String>) = EmulatorBackend.seed(
        "users", uid.value,
        """"id":{"stringValue":"${uid.value}"},"blockedUserIds":{"arrayValue":{"values":[${blocked.joinToString(",") { """{"stringValue":"$it"}""" }}]}}""",
    )

    private fun tagsOf(user: JSONObject): List<String> {
        val values = user.optJSONObject("followedTags")?.optJSONObject("arrayValue")?.optJSONArray("values") ?: return emptyList()
        return (0 until values.length()).map { values.getJSONObject(it).getString("stringValue") }
    }

    private fun withoutTagFields(user: JSONObject): String =
        canonical(JSONObject(user.toString()).apply { remove("followedTags"); remove("updatedAt") })

    /** キーの並びを揃えた文字列（エミュレータが返すキーの順は、書き換えると変わる）。 */
    private fun canonical(value: Any?): String = when (value) {
        is JSONObject -> value.keys().asSequence().sorted().joinToString(",", "{", "}") { "\"$it\":${canonical(value.get(it))}" }
        is JSONArray -> (0 until value.length()).joinToString(",", "[", "]") { canonical(value.get(it)) }
        else -> value.toString()
    }

    private fun JSONObject.str(key: String): String? = optJSONObject(key)?.optString("stringValue")

    private companion object {
        const val LOG_TAG = "FollowRace"
        const val EMAIL = "follow@example.com"
        const val PASSWORD = "pass1234"
        const val FOLLOWS = "follows"
        const val INJECTED_AT = "2026-10-14T00:00:00Z"
        const val RACE_TIMEOUT_MS = 60_000L

        /** 前後の空白と大文字を含むタグ（変えずに保存されることを見る）。 */
        const val TAG = " Blue Sky "
        val OTHER = Uid("other-user")
        val FOLLOWED = Uid("followed-user")
        val FAN = Uid("fan-user")
    }
}
