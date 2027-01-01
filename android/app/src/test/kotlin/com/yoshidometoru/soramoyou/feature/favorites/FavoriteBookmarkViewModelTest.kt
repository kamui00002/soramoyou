// ⭐️ 🔖 を押したときの知らせと計測の単体テスト（android-favorites 要件 1.10〜1.12・7.11・8.1・8.2・8.11〜8.13・8.16〜8.18）
package com.yoshidometoru.soramoyou.feature.favorites

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.PostDocumentReader
import com.yoshidometoru.soramoyou.data.remote.read.ReadOutcome
import com.yoshidometoru.soramoyou.data.remote.write.FakeFirestoreWriteClient
import com.yoshidometoru.soramoyou.data.remote.write.RecordingAnalytics
import com.yoshidometoru.soramoyou.data.repository.ALL_WRITES_ENABLED
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteRepository
import com.yoshidometoru.soramoyou.data.repository.DefaultFavoriteStateStore
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import com.yoshidometoru.soramoyou.data.repository.FavoriteRepository
import com.yoshidometoru.soramoyou.data.repository.realWriteGateway
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.post
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking

/** 状態の置き場は本物を使い、読み書きの終わる時だけを偽物で止める。 */
class FavoriteBookmarkViewModelTest {

    private val me = Uid("me")
    private var signedIn: Uid? = me
    private val repository = FakeFavoriteRepository()
    private val analytics = RecordingFeatureAnalytics()
    private val session = FakeSessionManager()
    private val store = store(repository)
    private val sky = post("sky", author = "alice")

    private fun store(repository: FavoriteRepository) = DefaultFavoriteStateStore(repository, analytics, { signedIn }, session)

    private fun viewModel(
        source: FavoriteSource = FavoriteSource.HOME_CARD,
        store: DefaultFavoriteStateStore = this.store,
        scope: CoroutineScope = immediateScope(),
    ) = FavoriteBookmarkViewModel(store, analytics, { signedIn }, source, scope)

    private fun finish(result: AppResult<Unit> = AppResult.Ok(Unit)) = repository.writes.last().answer.complete(result)

    private val failed = AppResult.Err(AppError.Network)

    private fun toggled(isSaved: Boolean, source: String, isOwn: Boolean) = EventName.FAVORITE_TOGGLED to mapOf(
        "is_favorited" to ParamValue.B(isSaved),
        "source" to ParamValue.S(source),
        "is_own_post" to ParamValue.B(isOwn),
    )

    // ── 失敗の知らせ（要件 1.10・1.11）──

    @Test
    fun `表示中に失敗したら、保存と解除で違う文で知らせ、閉じると消える`() {
        val vm = viewModel().apply { onShown(true) }
        vm.toggle(sky)
        assertNull(vm.failure.value, "まだ通信中")
        finish(failed)
        assertEquals(R.string.favorites_add_failed, vm.failure.value)
        vm.dismissFailure()
        assertNull(vm.failure.value)

        vm.toggle(sky)
        finish()
        vm.toggle(sky)
        finish(failed)
        assertEquals(R.string.favorites_remove_failed, vm.failure.value)

        // 出したまま別の投稿の保存に失敗したら、新しい方の文に替わる
        vm.toggle(post("other"))
        finish(failed)
        assertEquals(R.string.favorites_add_failed, vm.failure.value)
    }

    @Test
    fun `表示していない間に届いた失敗は捨て、戻っても出さない`() {
        val vm = viewModel().apply { onShown(true) }
        vm.toggle(sky)
        vm.onShown(false)
        finish(failed)
        vm.onShown(true)
        assertNull(vm.failure.value)
    }

    @Test
    fun `押したときに表示していなくても、届いたときに表示していれば知らせる`() {
        val vm = viewModel().apply { onShown(true) }
        vm.toggle(sky)
        vm.onShown(false)
        vm.onShown(true)
        finish(failed)
        assertEquals(R.string.favorites_add_failed, vm.failure.value)
    }

    @Test
    fun `同じ投稿を2つの画面が出していても、知らせは押した側だけに出る`() {
        val pressed = viewModel(FavoriteSource.POST_DETAIL).apply { onShown(true) }
        val other = viewModel(FavoriteSource.HOME_CARD).apply { onShown(true) }
        pressed.toggle(sky)
        assertEquals(true, other.known.value[sky.postId]?.isSaved, "状態は共有する")
        finish(failed)
        assertEquals(R.string.favorites_add_failed, pressed.failure.value)
        assertNull(other.failure.value)
    }

    @Test
    fun `圏外で押すと、書き込みを送らずに元の表示へ戻し、知らせる`() {
        val client = FakeFirestoreWriteClient()
        val writeAnalytics = RecordingAnalytics()
        val offline = DefaultFavoriteRepository(
            gateway = realWriteGateway(client, writeAnalytics, ALL_WRITES_ENABLED, signedInUid = me),
            reader = FakeFirestoreReader(),
            postReader = object : PostDocumentReader {
                override fun read(raw: RawDocument): ReadOutcome = error("このテストでは使わない")
            },
            analytics = writeAnalytics,
            currentUid = { me },
            isOnline = { false },
            reportUnreadable = {},
        )
        val vm = viewModel(store = store(offline)).apply { onShown(true) }

        vm.toggle(sky)
        assertEquals(R.string.favorites_add_failed, vm.failure.value)
        assertTrue(vm.known.value.isEmpty())
        assertEquals(0, client.calls.size)
        assertEquals(emptyList(), analytics.events)
    }

    // ── 計測（要件 8.11〜8.13・8.16・8.17）──

    @Test
    fun `成功したら、押した場所と自分の投稿かどうかを付けて1回だけ送る`() {
        val sources = mapOf(
            FavoriteSource.HOME_CARD to "home_card",
            FavoriteSource.TAG_DETAIL to "tag_detail",
            FavoriteSource.POST_DETAIL to "post_detail",
        )
        assertEquals(FavoriteSource.entries.toSet(), sources.keys)
        for ((source, raw) in sources) {
            for (author in listOf("me", "alice")) {
                analytics.events.clear()
                val vm = viewModel(source)
                val target = post("$raw-$author", author)
                vm.toggle(target)
                assertEquals(emptyList(), analytics.events, "まだ通信中")
                finish()
                vm.toggle(target)
                finish()
                // 項目を丸ごと比べるので、投稿の ID や uid が増えていれば赤になる
                assertEquals(listOf(toggled(true, raw, author == "me"), toggled(false, raw, author == "me")), analytics.events)
            }
        }
    }

    @Test
    fun `失敗・何もしていない・ログアウトの後では計測せず、後の2つでは知らせもしない`() {
        val vm = viewModel().apply { onShown(true) }
        vm.toggle(sky)
        // 通信中の 2 回目は何もしない
        vm.toggle(sky)
        assertEquals(1, repository.writes.size)
        assertNull(vm.failure.value)
        finish(failed)
        vm.dismissFailure()

        for (result in listOf(AppResult.Ok(Unit), failed)) {
            vm.toggle(sky)
            runBlocking { session.clearLocalUserData() }
            finish(result)
            assertNull(vm.failure.value)
        }

        signedIn = null
        vm.toggle(sky)
        assertNull(vm.failure.value)
        assertEquals(emptyList(), analytics.events)
    }

    @Test
    fun `画面を閉じた後に成功しても計測し、失敗しても知らせは出さない`() {
        val scope = immediateScope()
        val vm = viewModel(scope = scope)
        vm.toggle(sky)
        scope.cancel()
        finish()
        assertEquals(listOf(toggled(true, "home_card", isOwn = false)), analytics.events)

        val closing = immediateScope()
        val closed = viewModel(scope = closing).apply { onShown(true) }
        closed.toggle(sky)
        closing.cancel()
        finish(failed)
        assertNull(closed.failure.value)
        assertEquals(true, store.known.value[sky.postId]?.isSaved, "解除に失敗したので、保存済みに戻る")
    }
}
