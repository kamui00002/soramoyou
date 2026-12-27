// ⭐️ ホームの「今日のおすすめのそらもよう」カードの状態（DailyPickViewModel）の単体テスト（iOS: SoramoyouTests/DailyPickViewModelTests.swift の写し）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.repository.BlockedUsers
import com.yoshidometoru.soramoyou.data.repository.DeletedPosts
import com.yoshidometoru.soramoyou.data.repository.SessionState
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.feed.FakeBlockListRepository
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 見ること：今日の文書 → 無ければ前日の文書 → ブロック中の一覧 → 候補を先頭から 1 件ずつ、の順番と、「次へ」「止める」の分け方、
 * ブロック・削除の知らせを受けたときの差し替え、ログアウトでの破棄、計測の 1 回と中身。
 *
 * 固定の時刻は 2026-10-26T01:00:00Z（JST 10:00）→ 今日の鍵 "2026-10-26"・前日の鍵 "2026-10-25"（iOS の fixedNow と同じ。
 * DailyPickViewModelTests.swift:90）。偽物のスコープは Unconfined なので、結果を渡すとその場で続きが進む。
 * 見ている人は "viewer"。期待値の出どころは各テストの注記（iOS のテストの行）。iOS のゲストのテスト（:268）は、Android にゲストが無いので写さない。
 *
 * 壊すと赤になる所（DailyPickViewModel.kt。陽性対照は 1 つずつ別に流す）：
 * ① outcome() が DailyPickResolver に渡す集合を空にする → ブロック中の投稿者を飛ばす・ブロックの知らせで次へ替わる・知らせを取りこぼさないテスト
 * ② resolveLoad の今日の文書の失敗（PickRead.Failed）を前日へ回す → 今日の文書の失敗で前日に回らないテスト
 * ③ finishLoad の失敗の枝の `outcome(current.post) != SHOW` を消す → 読み直した一覧でブロックした人の投稿を下げるテスト
 * ④ replaceCurrentIfNotShowable の、次の候補を探す前の hide() を消す → 次の候補を待つ間もカードを下げるテスト
 * ⑤ 失敗の枝の `if (mutableItem.value == null)` を外す（いつでも unavailable を送る）→ 出している投稿を残した失敗では送らないテスト
 * ⑥ logUnavailableIfFirst の鍵に理由を入れる → 同じ日は理由が違っても 1 回のテスト
 * ⑦ resolveLoad の `+ blockedByNotification` を消す → 読み込み中のブロックの知らせを取りこぼさないテスト
 * ⑧ load の `settledLoadKey == loadKey` を、日付を見ない比較にする → 鍵が替われば取り直すテスト
 * ⑨ finishLoad 冒頭の世代の判定を外す → 古い読み込みの結果を捨てるテスト・ログアウト中の結果を捨てるテスト
 * ⑩ discardState を空にする → ログアウトで状態を捨てるテスト
 * ⑪ ブロック中の一覧の失敗の枝の `blockedLoadedFor != loadViewer` を常に false にする → 1 度も読めていなければ止めるテスト
 *   （常に true にする → 読めた後の失敗で続けるテスト）
 * ⑫ handlePostDeleted の removedPostIds への追加を外す → 消した投稿の知らせのテスト
 * ⑬ onRefreshCount の `previous != null` を外す → 最初の 1 回は取り直さないテスト
 * ⑭ show の sessionLog の判定を外す → 同じ日の鍵で shown を 1 回に抑えるテスト
 * ⑮ load の `blockedByNotification = emptySet()` を消す → ブロックを解除して読み直したら元の候補に戻るテスト
 */
class DailyPickViewModelTest {

    private class Fixture {
        val reader = FakeDailyPickReader()
        val posts = FakeDailyPickPostRepository()
        val blockList = FakeBlockListRepository()
        val authors = FakeDailyPickAuthors()
        val analytics = RecordingFeatureAnalytics()
        val session = MutableStateFlow<SessionState>(signedIn("viewer"))
        val blockedUsers = BlockedUsers()
        val deleted = DeletedPosts()
        val sessionLog = DailyPickSessionLog()
        var now: Instant = Instant.parse("2026-10-26T01:00:00Z")

        /** 変換できずに飛ばした候補の（道, 理由）。 */
        val unreadable = mutableListOf<Pair<String, String>>()

        fun viewModel(log: DailyPickSessionLog = sessionLog) = DailyPickViewModel(
            reader, posts, blockList, authors, analytics, session, immediateScope(), blockedUsers, deleted.events, log,
            { path, reason -> unreadable += path to reason },
        ) { now }

        /** 送ったイベントのうち、名前が [name] のものの項目。 */
        fun params(name: EventName): List<Map<String, ParamValue>> = analytics.events.filter { it.first == name }.map { it.second }
    }

    private companion object {
        fun signedIn(uid: String) = SessionState.SignedIn(Uid(uid), "x@example.com", isAnonymous = false)
        fun s(v: String) = ParamValue.S(v)
        val ITEM_KEYS = setOf("date_key", "candidate_index", "is_fallback_day", "is_guest", "is_own_post")
    }

    /** 2 件の候補（p1: kumo、p2: sora）が今日の文書にある状態。 */
    private fun twoCandidates(): Fixture = Fixture().apply {
        reader.put("2026-10-26", "p1", "p2")
        posts.posts["p1"] = testPost("p1", "kumo")
        posts.posts["p2"] = testPost("p2", "sora")
    }

    // 1. 今日の 1 件目が出る

    @Test
    fun `今日の文書の1件目が出て、名前と写真と計測が付く`() {
        // iOS: DailyPickViewModelTests.swift:103
        val f = twoCandidates()
        f.authors.names["kumo"] = AuthorDisplay.Named("くも", "https://example.com/kumo.jpg")
        val vm = f.viewModel()

        vm.load()

        val item = assertNotNull(vm.item.value)
        assertEquals(PostId("p1"), item.post.postId)
        assertEquals("2026-10-26", item.dateKey)
        assertEquals(0, item.candidateIndex)
        assertEquals(false, item.isFallbackDay)
        assertEquals("くも", item.authorName)
        assertEquals("https://example.com/kumo.jpg", item.author?.photoUrl)
        assertEquals(listOf(setOf(Uid("kumo"))), f.authors.ensureCalls, "名前と写真は同じ 1 回の取得で取る")
        assertEquals(listOf("2026-10-26"), f.reader.requested, "今日の文書があれば前日は読まない")
        assertEquals(listOf("p1"), f.posts.requested, "1 件目で決まれば 2 件目は読まない")
        assertEquals(
            listOf(
                mapOf(
                    "date_key" to s("2026-10-26"), "candidate_index" to ParamValue.L(0), "is_fallback_day" to ParamValue.B(false),
                    "is_guest" to ParamValue.B(false), "is_own_post" to ParamValue.B(false),
                ),
            ),
            f.params(EventName.DAILY_PICK_SHOWN),
        )
    }

    // 2. 今日が無く前日が出る

    @Test
    fun `今日の文書が無ければ前日の文書から出す`() {
        // iOS: :136
        val f = Fixture()
        f.reader.put("2026-10-25", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()

        vm.load()

        val item = assertNotNull(vm.item.value)
        assertEquals("2026-10-25", item.dateKey, "出している文書（前日）の鍵")
        assertEquals(true, item.isFallbackDay)
        assertEquals(listOf("2026-10-26", "2026-10-25"), f.reader.requested)
        val shown = f.params(EventName.DAILY_PICK_SHOWN).single()
        assertEquals(s("2026-10-25"), shown["date_key"])
        assertEquals(ParamValue.B(true), shown["is_fallback_day"])
    }

    // 3. 1 件目が出せなければ 2 件目

    @Test
    fun `削除済みの1件目は飛ばして2件目を出す`() {
        // iOS: :158（1 件目は posts に無い＝削除済み）
        val f = Fixture()
        f.reader.put("2026-10-26", "gone", "p2")
        f.posts.posts["p2"] = testPost("p2", "sora")
        val vm = f.viewModel()

        vm.load()

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
        assertEquals(1, vm.item.value?.candidateIndex)
        assertEquals(listOf("gone", "p2"), f.posts.requested)
    }

    @Test
    fun `権限なしと変換できない1件目も飛ばして次を出す`() {
        // iOS: PostAvailability.isUnavailable（権限なし・壊れた投稿は次へ。:158 と同じ筋）
        val f = Fixture()
        f.reader.put("2026-10-26", "np", "bad", "p3")
        f.posts.posts["p3"] = testPost("p3", "sora")
        f.posts.noPermission += "np"
        f.posts.unreadable += "bad"
        val vm = f.viewModel()

        vm.load()

        assertEquals(PostId("p3"), vm.item.value?.post?.postId)
        assertEquals(2, vm.item.value?.candidateIndex)
    }

    @Test
    fun `フォロワー限定の1件目は飛ばす`() {
        // iOS: :173
        val f = twoCandidates()
        f.posts.posts["p1"] = testPost("p1", "kumo", Visibility.FOLLOWERS)
        val vm = f.viewModel()

        vm.load()

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
        assertEquals(1, vm.item.value?.candidateIndex)
    }

    @Test
    fun `非公開の1件目は飛ばす`() {
        // iOS: :190
        val f = twoCandidates()
        f.posts.posts["p1"] = testPost("p1", "kumo", Visibility.PRIVATE)
        val vm = f.viewModel()

        vm.load()

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
    }

    @Test
    fun `ブロックしている投稿者の1件目は飛ばす`() {
        // iOS: :206
        val f = twoCandidates()
        f.posts.posts["p1"] = testPost("p1", "troll")
        f.blockList.result = AppResult.Ok(setOf(Uid("troll")))
        val vm = f.viewModel()

        vm.load()

        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "見ている人がブロックしている投稿者の投稿は出さない")
        assertEquals(1, vm.item.value?.candidateIndex)
        assertEquals(1, f.blockList.calls)
    }

    // 4. 1 件目が一時失敗なら出さない

    @Test
    fun `1件目が一時的に読めなければ出さずに止まり、2件目に回らない`() {
        // iOS: :224（代役に回すと「全員に同じ 1 枚」が崩れる）
        val f = twoCandidates()
        f.posts.transientFailures += "p1"
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertEquals(listOf("p1"), f.posts.requested, "2 件目は取りに行かない")
        assertTrue(f.params(EventName.DAILY_PICK_SHOWN).isEmpty())
        assertEquals(
            listOf(mapOf("reason" to s("load_failed"), "date_key" to s("2026-10-26"), "is_guest" to ParamValue.B(false))),
            f.params(EventName.DAILY_PICK_UNAVAILABLE),
        )
    }

    // 5. 両日とも無ければ出さない

    @Test
    fun `両日とも文書が無ければ出さず、ブロックの一覧も読まない`() {
        // iOS: :247
        val f = Fixture()
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertEquals(listOf("2026-10-26", "2026-10-25"), f.reader.requested)
        assertEquals(0, f.blockList.calls, "文書が無ければブロックの一覧も読まない")
        assertTrue(f.posts.requested.isEmpty())
        val unavailable = f.params(EventName.DAILY_PICK_UNAVAILABLE).single()
        assertEquals(s("no_document"), unavailable["reason"])
        assertEquals(s("2026-10-26"), unavailable["date_key"], "unavailable の date_key は今日の鍵")
        assertEquals(setOf("reason", "date_key", "is_guest"), unavailable.keys)
    }

    // 6. 全候補が出せない

    @Test
    fun `全部の候補が出せなければ all_skipped で出さない`() {
        // iOS: reasonAllSkipped（DailyPickViewModel.swift:94・:369）
        val f = Fixture()
        f.reader.put("2026-10-26", "a", "b")
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertEquals(s("all_skipped"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"])
    }

    // 7. ブロックの知らせで次へ

    @Test
    fun `出している投稿の投稿者をブロックしたら、文書を読み直さず次の候補に替える`() {
        // iOS: :292（陽性対照 ① で赤）
        val f = twoCandidates()
        f.authors.names["kumo"] = AuthorDisplay.Named("くも", "https://example.com/kumo.jpg")
        f.authors.names["sora"] = AuthorDisplay.Named("そら", "https://example.com/sora.jpg")
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: ブロック前は 1 件目が出ている")

        f.blockedUsers.notify(Uid("kumo"))

        val item = assertNotNull(vm.item.value)
        assertEquals(PostId("p2"), item.post.postId)
        assertEquals(1, item.candidateIndex)
        assertEquals("2026-10-26", item.dateKey)
        assertEquals("そら", item.authorName, "差し替えた投稿にも名前を付ける")
        assertEquals("https://example.com/sora.jpg", item.author?.photoUrl)
        assertEquals(listOf("2026-10-26"), f.reader.requested, "文書は読み直さない")
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size, "同じ date_key なので shown は 1 回のまま")
    }

    @Test
    fun `別の投稿者をブロックしても出している投稿は替えない`() {
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()

        f.blockedUsers.notify(Uid("sora"))

        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
        assertEquals(listOf("p1"), f.posts.requested)
    }

    @Test
    fun `次の候補が無ければカードを下げて all_skipped を送る`() {
        // iOS: :316（陽性対照 ① で赤）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: ブロック前は 1 件目が出ている")

        f.blockedUsers.notify(Uid("kumo"))

        assertNull(vm.item.value, "次の候補が無ければカードを下げる")
        val unavailable = f.params(EventName.DAILY_PICK_UNAVAILABLE).single()
        assertEquals(s("all_skipped"), unavailable["reason"])
        assertEquals(s("2026-10-26"), unavailable["date_key"])
    }

    @Test
    fun `ブロックの後、次の候補を待っている間もカードを下げておく`() {
        // iOS: :335（陽性対照 ④ で赤。先に下げないと、待つ間ブロックした人の投稿が出たまま押せる）
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId)

        f.posts.hold("p2")
        f.blockedUsers.notify(Uid("kumo"))

        assertTrue(f.posts.isHolding("p2"), "前提: 次の候補の取得で止まっている")
        assertNull(vm.item.value, "次の候補を待っている間も、ブロックした人の投稿は出さない")
        f.posts.release("p2")
        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "次の候補が取れたら出す")
        assertEquals(1, vm.item.value?.candidateIndex)
    }

    @Test
    fun `名前を待っている間にその投稿者をブロックしたら、その投稿は出さず次へ`() {
        // iOS: DailyPickViewModel.swift:429-430（名前を待つ間に知らせでブロックされたら、同じ規則でもう一度見て次へ）
        val f = twoCandidates()
        val gate = CompletableDeferred<Unit>()
        f.authors.gate = gate
        val vm = f.viewModel()
        vm.load()
        assertNull(vm.item.value, "前提: 名前の取得で止まっている")

        f.blockedUsers.notify(Uid("kumo"))
        gate.complete(Unit)

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
        assertEquals(1, vm.item.value?.candidateIndex)
    }

    // 8. 同じ鍵では取り直さない・force は取り直す

    @Test
    fun `同じ鍵では取り直さない`() {
        // iOS: :361
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()

        vm.load()
        vm.load()

        assertEquals(listOf("2026-10-26"), f.reader.requested, "2 回目の load では文書を読まない")
        assertEquals(listOf("p1"), f.posts.requested)
        assertEquals(1, f.blockList.calls)
        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
    }

    @Test
    fun `出すものが無いと確定した鍵も取り直さない`() {
        // iOS: :376
        val f = Fixture()
        val vm = f.viewModel()

        vm.load()
        vm.load()

        assertEquals(listOf("2026-10-26", "2026-10-25"), f.reader.requested)
    }

    @Test
    fun `強制のときは同じ鍵でも取り直すが、shown は 1 回のまま`() {
        // iOS: :387
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()

        vm.load()
        vm.load(force = true)

        assertEquals(listOf("2026-10-26", "2026-10-26"), f.reader.requested)
        assertEquals(listOf("p1", "p1"), f.posts.requested)
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size, "取り直しても shown は 1 回")
    }

    @Test
    fun `朝7時をまたいで戻ったら、強制しなくても新しい日の1枚に替わる`() {
        // iOS: :401（陽性対照 ⑧ で赤）。6:59:59 JST は 21 時間 − 1 秒後、7:00 JST は 21 時間後
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.reader.put("2026-10-27", "p2")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        f.posts.posts["p2"] = testPost("p2", "sora")
        val start = f.now
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: 10/26 の 1 枚が出ている")

        f.now = start.plusSeconds(21 * 3600 - 1)
        vm.load()
        assertEquals(listOf("2026-10-26"), f.reader.requested, "7 時より前は同じ鍵なので読まない")

        f.now = start.plusSeconds(21 * 3600)
        vm.load()

        val item = assertNotNull(vm.item.value)
        assertEquals(PostId("p2"), item.post.postId)
        assertEquals("2026-10-27", item.dateKey)
        assertEquals(listOf("2026-10-26", "2026-10-27"), f.reader.requested)
        assertEquals(2, f.params(EventName.DAILY_PICK_SHOWN).size, "shown は date_key ごとに 1 回＝新しい日にもう 1 回")
    }

    // 9. shown は同じ date_key で 1 回だけ

    @Test
    fun `ViewModel が作り直されても、同じ記録係なら shown を重ねて送らない`() {
        // iOS: :439（タブの切り替えでホームが作り直されても重ねない）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")

        val first = f.viewModel()
        first.load()
        val second = f.viewModel()
        second.load()

        assertEquals(PostId("p1"), second.item.value?.post?.postId, "作り直した ViewModel でもカードは出る")
        assertEquals(2, f.reader.requested.size, "前提: 2 つの ViewModel がそれぞれ読み込んだ")
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size)
    }

    // 10. 今日の文書が一時的に読めなければ前日に回らない

    @Test
    fun `今日の文書が読めないときは前日の文書に回らない`() {
        // iOS: :457（陽性対照 ② で赤）
        val f = Fixture()
        f.reader.errors["2026-10-26"] = AppError.Network
        f.reader.put("2026-10-25", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertEquals(listOf("2026-10-26"), f.reader.requested, "前日の鍵では読まない")
        assertTrue(f.posts.requested.isEmpty())
        assertEquals(s("load_failed"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"])
    }

    @Test
    fun `前日の文書が読めないときも止まる`() {
        // iOS: DailyPickViewModel.swift:319-325（今日の文書が無く、前日の読み取りが失敗したら止める）
        val f = Fixture()
        f.reader.errors["2026-10-25"] = AppError.Network
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertEquals(s("load_failed"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"])
    }

    // 11. 失敗・見ている人の切り替え・読み込み中のブロック

    @Test
    fun `強制の読み直しが一時失敗で止まっても、読み直した一覧でブロックした人の投稿は残さない`() {
        // iOS: :501（陽性対照 ③ で赤。別の端末でブロックした後の引っ張って更新が、候補の取得の一時失敗で止まったとき）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: ブロック前は 1 件目が出ている")

        f.blockList.result = AppResult.Ok(setOf(Uid("kumo")))
        f.posts.transientFailures += "p1"
        vm.load(force = true)

        assertEquals(2, f.blockList.calls, "前提: 引っ張って更新でブロックの一覧を読み直した")
        assertNull(vm.item.value, "一時失敗でも、読み直した一覧でブロックしている人の投稿は残さない")
    }

    @Test
    fun `同じ日の unavailable は理由が違っても 1 回で、最初の理由だけが届く`() {
        // iOS: :519（陽性対照 ⑥ で赤）
        val f = Fixture()
        f.reader.errors["2026-10-26"] = AppError.Network
        val vm = f.viewModel()
        vm.load()

        // 一時失敗の後は取り直す。今度は両日とも文書が無い＝別の理由で出せない
        f.reader.errors.clear()
        vm.load()

        assertEquals(listOf("2026-10-26", "2026-10-26", "2026-10-25"), f.reader.requested, "前提: 2 回目の load で取り直し、no_document まで進んだ")
        assertEquals(s("load_failed"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"], "その日に最初に起きた理由だけが届く")
    }

    @Test
    fun `名前が取れなくてもカードは出し、名前は代替になる`() {
        // iOS: :541（取れなかった名前は nil＝カードは「ユーザー」）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel() // 名前を入れていない偽物は、本物と同じく代替の表示を入れる

        vm.load()

        val item = assertNotNull(vm.item.value)
        assertEquals("ユーザー", item.authorName)
        assertNull(item.author?.photoUrl)
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size)
    }

    @Test
    fun `ブロックの一覧を読んでいる間に受けたブロックの知らせを取りこぼさない`() {
        // iOS: :561（陽性対照 ⑦ で赤）
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: ブロック前は 1 件目が出ている")

        // 引っ張って更新がブロックの一覧の読み込みで止まっている間に、投稿の詳細で kumo をブロックする
        f.blockList.holds = true
        vm.load(force = true)
        f.blockedUsers.notify(Uid("kumo"))
        assertNull(vm.item.value, "前提: 進行中の読み込みがあるので、ブロックを受けたら下げるだけ")

        // サーバーの一覧にはまだ kumo が入っていない（空のまま返る）
        f.blockList.completeLast(AppResult.Ok(emptySet()))

        val item = assertNotNull(vm.item.value)
        assertEquals(PostId("p2"), item.post.postId, "読み込み中に受けたブロックも合わせて、p1 を飛ばす")
        assertEquals(1, item.candidateIndex)
    }

    @Test
    fun `ブロックを解除して読み直したら、前に知らせで足した人の投稿が元の候補に戻る`() {
        // Android の追加（FeedViewModel の blockedSinceRefresh と同じ筋）。ViewModel がタブの行き来で残るので、知らせの分を持ち越すと解除が戻らない。
        // 陽性対照 ⑮ で赤（load の冒頭の blockedByNotification の初期化を消すと、p2 のまま）
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        f.blockedUsers.notify(Uid("kumo"))
        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "前提: ブロックの知らせで次の候補に替わっている")

        // 設定で解除した（解除は知らせない）。サーバーの一覧はもう kumo を含まない
        f.blockList.result = AppResult.Ok(emptySet())
        vm.load(force = true)

        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "解除した人の投稿は元の候補に戻る")
        assertEquals(0, vm.item.value?.candidateIndex)
    }

    @Test
    fun `読み直しを始めた後に受けたブロックの知らせは、解除済みの一覧が返っても残る`() {
        // 上のテストの裏。初期化を「一覧が返ったとき」へ動かすと、読み込み中の知らせを落とす
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        f.blockedUsers.notify(Uid("kumo"))

        f.blockList.holds = true
        vm.load(force = true)
        f.blockedUsers.notify(Uid("kumo")) // 読み直しの途中でもう一度ブロックした
        f.blockList.completeLast(AppResult.Ok(emptySet()))

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
    }

    // そのほかの決まり

    @Test
    fun `shown と tapped の項目は許した 5 つだけで、tapped は押すたびに送る`() {
        // iOS: :592（uid・名前・説明を送らない。自分の投稿が選ばれた日は is_own_post が true）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "viewer", caption = "朝焼け")
        f.authors.names["viewer"] = AuthorDisplay.Named("わたし", null)
        val vm = f.viewModel()
        vm.load()

        vm.recordTapped()
        vm.recordTapped()

        assertEquals(ITEM_KEYS, f.params(EventName.DAILY_PICK_SHOWN).single().keys)
        val tapped = f.params(EventName.DAILY_PICK_TAPPED)
        assertEquals(2, tapped.size, "tapped はタップのたびに送る")
        assertEquals(ITEM_KEYS, tapped.first().keys)
        assertEquals(ParamValue.B(true), tapped.first()["is_own_post"])
        // 計測の値に、投稿の ID・uid・名前・説明が入っていない
        val sent = f.analytics.events.flatMap { it.second.values }.filterIsInstance<ParamValue.S>().map { it.v }
        assertTrue(sent.none { it in setOf("p1", "viewer", "わたし", "朝焼け") }, "送った文字: $sent")
    }

    @Test
    fun `出しているものが無いときの tapped は何も送らない`() {
        // iOS: :613
        val f = Fixture()
        val vm = f.viewModel()
        vm.load()

        vm.recordTapped()

        assertTrue(f.params(EventName.DAILY_PICK_TAPPED).isEmpty())
    }

    @Test
    fun `強制の読み直しの一時失敗では出している投稿を消さず、次の呼び出しで取り直す`() {
        // iOS: :623
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        vm.load()

        f.posts.transientFailures += "p1"
        vm.load(force = true)
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "一時失敗では出している投稿を消さない")

        f.posts.transientFailures.clear()
        vm.load()
        assertEquals(3, f.reader.requested.size, "失敗の後は、強制でなくても取り直す")
        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
    }

    @Test
    fun `出している投稿を残した失敗では unavailable を送らない`() {
        // iOS: :641（陽性対照 ⑤ で赤）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        vm.load()

        f.posts.transientFailures += "p1"
        vm.load(force = true)

        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: 一時失敗では出している投稿を残す")
        assertTrue(f.params(EventName.DAILY_PICK_UNAVAILABLE).isEmpty(), "カードが出ているので「出せなかった」は送らない")
    }

    @Test
    fun `ブロックの一覧が 1 度も読めなければ出さずに止まる`() {
        // iOS: :660（ブロックの一覧が読めないまま出すと、ブロック中の人の投稿を出してしまうかもしれない）
        val f = twoCandidates()
        f.blockList.result = AppResult.Err(AppError.Network)
        val vm = f.viewModel()

        vm.load()

        assertNull(vm.item.value)
        assertTrue(f.posts.requested.isEmpty(), "候補を取りに行かない")
        assertEquals(s("load_failed"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"])
    }

    @Test
    fun `ブロックの一覧が読めた後の失敗では、直前の集合と知らせで足した分で続ける`() {
        // iOS に対応物は無い（Android は、フィードと同じく直前の集合を保つ側に倒す。DailyPickViewModel の注記）
        val f = twoCandidates()
        f.blockList.result = AppResult.Ok(setOf(Uid("troll")))
        f.posts.posts["p1"] = testPost("p1", "troll")
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "前提: troll の p1 を飛ばして p2 が出ている")

        f.blockedUsers.notify(Uid("sora"))
        assertNull(vm.item.value, "前提: sora をブロックして、次の候補が無いので下げた")
        f.blockList.result = AppResult.Err(AppError.Network)
        vm.load(force = true)

        assertNull(vm.item.value, "一覧の取得に失敗しても、troll と sora の投稿は出さない")
        // 失敗で止まっていたら候補を取りに行かない。続けて候補を見たこと（強制の読み直しで 2 件を取り直した）を確かめる
        assertEquals(listOf("p1", "p2", "p1", "p2"), f.posts.requested)
        assertEquals(s("all_skipped"), f.params(EventName.DAILY_PICK_UNAVAILABLE).single()["reason"])
    }

    // 古い読み込みの結果は捨てる

    @Test
    fun `後から始めた読み込みがあれば、古い読み込みの結果は捨てる`() {
        // iOS: DailyPickViewModel.swift:240-242（世代の判定）。陽性対照 ⑨ で赤（判定を外すと、古い p1 が新しい p2 を上書きする）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        f.posts.posts["p2"] = testPost("p2", "sora")
        val vm = f.viewModel()
        f.posts.hold("p1")
        vm.load()
        assertTrue(f.posts.isHolding("p1"), "前提: 1 つ目の読み込みは p1 の取得で止まっている")

        // 文書が替わった後の強制の読み直しは p2 を出す
        f.reader.put("2026-10-26", "p2")
        vm.load(force = true)
        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "前提: 2 つ目の読み込みが p2 を出した")
        f.posts.release("p1")

        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "古い読み込みの p1 で上書きしない")
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size, "shown は同じ日の鍵で 1 回（古い結果は出ていない）")
    }

    @Test
    fun `同じ鍵の読み込みが進行中なら強制でない呼び出しは重ねない`() {
        // iOS: :229（起動時などに重なっても、同じ鍵の読み込みが進行中なら重ねない）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        f.posts.hold("p1")

        vm.load()
        vm.load()
        f.posts.release("p1")

        assertEquals(listOf("2026-10-26"), f.reader.requested)
        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
    }

    // ログアウト・別の人

    @Test
    fun `ログアウトしたら状態を捨て、別の人でログインしたら読み直す`() {
        // iOS: :478（前の人の画面で出したものを、別の人に残さない）。陽性対照 ⑩ で赤
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        f.authors.names["kumo"] = AuthorDisplay.Named("くも", null)
        val vm = f.viewModel()
        vm.load()
        assertEquals("くも", vm.item.value?.authorName, "前提: 前の人の読み込みで、名前つきで出ている")

        f.session.value = SessionState.SignedOut
        assertNull(vm.item.value, "ログアウトしたらカードを下げる")
        vm.load()
        assertNull(vm.item.value, "ログインしていなければ読まない")
        assertEquals(1, f.reader.requested.size)

        f.session.value = signedIn("other")
        vm.load()

        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
        assertEquals(2, f.reader.requested.size, "別の人なので取り直す")
        assertEquals(2, f.blockList.calls, "ブロックの一覧も別の人のものを読み直す")
    }

    @Test
    fun `ログアウトで前の人のブロックの知らせも捨てる`() {
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        f.blockedUsers.notify(Uid("kumo"))
        assertEquals(PostId("p2"), vm.item.value?.post?.postId, "前提: kumo をブロックして p2 が出ている")

        f.session.value = SessionState.SignedOut
        f.session.value = signedIn("other")
        vm.load()

        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前の人がブロックした kumo は、別の人の画面では飛ばさない")
    }

    @Test
    fun `読み込みの途中でログアウトしたら、その結果は捨てる`() {
        // 陽性対照 ⑨ で赤（世代の判定を外すと、ログアウト後にカードが出る）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()
        f.posts.hold("p1")
        vm.load()

        f.session.value = SessionState.SignedOut
        f.posts.release("p1")

        assertNull(vm.item.value)
        assertTrue(f.params(EventName.DAILY_PICK_SHOWN).isEmpty())
    }

    // 自分が消した投稿

    @Test
    fun `出している投稿を自分が消したら、次の候補に替える`() {
        // iOS に対応物は無い（Android の追加。ブロックと同じ筋）。陽性対照 ⑫ で赤
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        assertEquals(PostId("p1"), vm.item.value?.post?.postId)

        f.deleted.notify(PostId("p1"))

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
        assertEquals(1, vm.item.value?.candidateIndex)
        assertEquals(listOf("2026-10-26"), f.reader.requested, "文書は読み直さない")
    }

    @Test
    fun `消した投稿は、次の読み直しで読めてしまっても出さない`() {
        // 消した直後の読み直しで、まだ消えていない古い結果が返っても戻らない
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        f.deleted.notify(PostId("p1"))

        vm.load(force = true)

        assertEquals(PostId("p2"), vm.item.value?.post?.postId)
    }

    @Test
    fun `出している投稿でない投稿を消しても何も変わらない`() {
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()

        f.deleted.notify(PostId("p2"))

        assertEquals(PostId("p1"), vm.item.value?.post?.postId)
        assertEquals(listOf("p1"), f.posts.requested)
    }

    // 引っ張って更新の回数

    @Test
    fun `回数を受けた最初の 1 回は普通の読み込みで、変わったときだけ強制する`() {
        // 陽性対照 ⑬ で赤（previous != null を外すと、回転後の同じ回数でも取り直す）
        val f = Fixture()
        f.reader.put("2026-10-26", "p1")
        f.posts.posts["p1"] = testPost("p1", "kumo")
        val vm = f.viewModel()

        vm.onRefreshCount(3) // 回転・プロセスの復元で、0 以外の回数から始まっても取り直さない
        vm.onRefreshCount(3) // 詳細から戻った後などの、同じ回数
        assertEquals(listOf("2026-10-26"), f.reader.requested)

        vm.onRefreshCount(4) // 引っ張って更新した

        assertEquals(listOf("2026-10-26", "2026-10-26"), f.reader.requested)
        assertEquals(1, f.params(EventName.DAILY_PICK_SHOWN).size)
    }

    // 失敗の記録

    @Test
    fun `今日・前日の文書が読めなければ、失敗の種類を記録する`() {
        listOf("2026-10-26", "2026-10-25").forEach { failedKey ->
            val f = Fixture()
            f.reader.errors[failedKey] = AppError.Network

            f.viewModel().load()

            assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "DailyPickViewModel.load"), f.analytics.errors, failedKey)
        }
    }

    @Test
    fun `候補の取得の一時的な失敗は記録し、出している投稿を残した失敗でも、次の候補を探す途中の失敗でも同じ`() {
        val f = twoCandidates()
        val vm = f.viewModel()
        vm.load()
        assertEquals(emptyList(), f.analytics.errors, "前提: 出せたときは記録しない")

        f.posts.transientFailures += "p1"
        vm.load(force = true)
        assertEquals(PostId("p1"), vm.item.value?.post?.postId, "前提: 一時失敗では出している投稿を残す")
        assertEquals(listOf<Pair<AppError, String>>(AppError.Network to "DailyPickViewModel.load"), f.analytics.errors)

        f.posts.transientFailures += "p2"
        f.blockedUsers.notify(Uid("kumo"))
        assertEquals(2, f.analytics.errors.size)
    }

    @Test
    fun `もう出せない候補・文書が無い日・ブロックの一覧の失敗は、ここでは失敗として記録しない`() {
        // ブロックの一覧の失敗は BlockListRepository が記録済み（二重に数えない）
        val gone = Fixture()
        gone.reader.put("2026-10-26", "deleted", "np")
        gone.posts.noPermission += "np"
        gone.viewModel().load()
        assertEquals(emptyList(), gone.analytics.errors)

        val none = Fixture()
        none.viewModel().load()
        assertEquals(emptyList(), none.analytics.errors)

        val blockList = twoCandidates()
        blockList.blockList.result = AppResult.Err(AppError.Network)
        blockList.viewModel().load()
        assertEquals(emptyList(), blockList.analytics.errors)
    }

    @Test
    fun `捨てた古い読み込みの失敗は記録しない`() {
        val f = twoCandidates()
        f.posts.transientFailures += "p1"
        f.posts.hold("p1")
        val vm = f.viewModel()
        vm.load()

        f.session.value = SessionState.SignedOut
        f.posts.release("p1")

        assertEquals(emptyList(), f.analytics.errors)
    }

    @Test
    fun `変換できない候補だけ、道と理由を残して次へ回し、計測には送らない`() {
        val f = Fixture()
        f.reader.put("2026-10-26", "np", "bad", "p3")
        f.posts.posts["p3"] = testPost("p3", "sora")
        f.posts.noPermission += "np"
        f.posts.unreadable += "bad"

        val vm = f.viewModel()
        vm.load()

        assertEquals(PostId("p3"), vm.item.value?.post?.postId)
        assertEquals(listOf("posts/bad" to "test"), f.unreadable)
        assertEquals(emptyList(), f.analytics.errors)
        assertEquals(listOf(EventName.DAILY_PICK_SHOWN), f.analytics.events.map { it.first })
    }
}
