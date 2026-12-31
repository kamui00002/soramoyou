// ⭐️ 検索の条件・読み方の決め方・端末側の絞り込み・結果の欄の出し分けの単体テスト（純粋な計算）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.SearchCondition
import com.yoshidometoru.soramoyou.feature.feed.post
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値の出どころ：
 * - 読み方の優先（ハッシュタグ → 色。ハッシュタグがあれば色は端末で絞る）：iOS の PostQueryBuilder.swift:42-79・:153
 * - 空白の除き方・条件の有無：SearchViewModel.swift:38-40・:140-145
 * - 結果の欄の出し分け：SearchView.swift:38・:308-330
 * - 「ハッシュタグ＋時間帯・空の種類は、タグで読んで端末側で絞る」：利用者の決定（2026-12-23）
 */
class SearchCriteriaTest {

    private val blue = "#0000FF"

    // ── 条件 ──

    @Test
    fun `条件が1つも無ければ条件なし、空白だけのハッシュタグも条件なし`() {
        assertFalse(SearchCriteria().hasCriteria)
        assertFalse(SearchCriteria(hashtag = "  \n\t ").hasCriteria)
        assertNull(SearchCriteria(hashtag = "  \n ").hashtagOrNull)
    }

    @Test
    fun `どれか1つでもあれば条件あり`() {
        assertTrue(SearchCriteria(hashtag = "空").hasCriteria)
        assertTrue(SearchCriteria(color = blue).hasCriteria)
        assertTrue(SearchCriteria(timeOfDay = TimeOfDay.NIGHT).hasCriteria)
        assertTrue(SearchCriteria(skyType = SkyType.STORM).hasCriteria)
    }

    @Test
    fun `ハッシュタグは前後の空白と改行だけを除き、先頭のシャープと途中の空白は残す`() {
        assertEquals("sky", SearchCriteria(hashtag = " \n sky\t ").trimmedHashtag)
        // iOS も # を外さない（SearchViewModel.swift:38）。外すと、保存された「#」入りのタグを探せなくなる
        assertEquals("#sky", SearchCriteria(hashtag = " #sky ").trimmedHashtag)
        assertEquals("a b", SearchCriteria(hashtag = "a b").trimmedHashtag)
        // 全角の空白も空白として除く（Swift の whitespacesAndNewlines と同じ）
        assertEquals("夕焼け", SearchCriteria(hashtag = "\u3000夕焼け\u3000").trimmedHashtag)
    }

    // ── 読み方 ──

    @Test
    fun `条件が無ければ読まない`() {
        assertNull(searchPlanOf(SearchCriteria()))
        assertNull(searchPlanOf(SearchCriteria(hashtag = "   ")))
    }

    @Test
    fun `単独の条件は、その形で読み、端末では絞らない`() {
        assertEquals(SearchReadPlan(SearchCondition.Hashtag("空")), searchPlanOf(SearchCriteria(hashtag = " 空 ")))
        assertEquals(SearchReadPlan(SearchCondition.Color(blue)), searchPlanOf(SearchCriteria(color = blue)))
        assertEquals(
            SearchReadPlan(SearchCondition.ByTimeOfDay(TimeOfDay.EVENING)),
            searchPlanOf(SearchCriteria(timeOfDay = TimeOfDay.EVENING)),
        )
        assertEquals(
            SearchReadPlan(SearchCondition.BySkyType(SkyType.SUNSET)),
            searchPlanOf(SearchCriteria(skyType = SkyType.SUNSET)),
        )
    }

    @Test
    fun `ハッシュタグがあれば、他の条件が何でもタグで読み、色・時間帯・空の種類を端末で絞る`() {
        assertEquals(
            SearchReadPlan(SearchCondition.Hashtag("sky"), color = blue, timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR),
            searchPlanOf(SearchCriteria("sky", blue, TimeOfDay.MORNING, SkyType.CLEAR)),
        )
        assertEquals(
            SearchReadPlan(SearchCondition.Hashtag("sky"), timeOfDay = TimeOfDay.NIGHT),
            searchPlanOf(SearchCriteria(hashtag = "sky", timeOfDay = TimeOfDay.NIGHT)),
        )
    }

    @Test
    fun `ハッシュタグが無ければ、色、時間帯、空の種類の順に読む形を選び、残りは端末で絞る`() {
        assertEquals(
            SearchReadPlan(SearchCondition.Color(blue), timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR),
            searchPlanOf(SearchCriteria(color = blue, timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR)),
        )
        assertEquals(
            SearchReadPlan(SearchCondition.ByTimeOfDay(TimeOfDay.MORNING), skyType = SkyType.CLEAR),
            searchPlanOf(SearchCriteria(timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR)),
        )
    }

    // ── 端末側の絞り込み ──

    private fun tagged(
        id: String,
        colors: List<String>? = null,
        timeOfDay: TimeOfDay? = null,
        skyType: SkyType? = null,
    ): PostView = post(id).copy(skyColors = colors, timeOfDay = timeOfDay, skyType = skyType)

    @Test
    fun `色は、投稿の色の一覧に完全一致で含まれるものだけ残し、一覧が無い投稿は除く`() {
        val plan = SearchReadPlan(SearchCondition.Hashtag("空"), color = blue)
        val posts = listOf(
            tagged("has", colors = listOf("#FF0000", blue)),
            tagged("other", colors = listOf("#FF0000")),
            tagged("none", colors = null),
            tagged("lower", colors = listOf("#0000ff")),
        )

        assertEquals(listOf("has"), applySearchFilters(posts, plan).map { it.postId.value })
    }

    @Test
    fun `時間帯と空の種類は、一致するものだけ残し、読めない値の投稿は除く`() {
        val plan = SearchReadPlan(SearchCondition.Hashtag("空"), timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR)
        val posts = listOf(
            tagged("both", timeOfDay = TimeOfDay.MORNING, skyType = SkyType.CLEAR),
            tagged("timeOnly", timeOfDay = TimeOfDay.MORNING, skyType = SkyType.STORM),
            tagged("skyOnly", timeOfDay = TimeOfDay.NIGHT, skyType = SkyType.CLEAR),
            tagged("unknown", timeOfDay = null, skyType = null),
        )

        assertEquals(listOf("both"), applySearchFilters(posts, plan).map { it.postId.value })
    }

    @Test
    fun `絞る条件が無ければ、並びも件数もそのまま`() {
        val posts = listOf(tagged("b"), tagged("a"), tagged("c"))

        assertEquals(posts, applySearchFilters(posts, SearchReadPlan(SearchCondition.Hashtag("空"))))
    }

    // ── 結果の欄 ──

    private fun state(
        criteria: SearchCriteria = SearchCriteria(),
        results: List<PostView> = emptyList(),
        isLoading: Boolean = false,
        error: AppError? = null,
        offline: Boolean = false,
    ) = SearchUiState(criteria, results, isLoading, error, offline)

    @Test
    fun `条件も結果も読み込みも無ければ何も出さない`() {
        assertEquals(SearchContent.NONE, searchContentOf(state()))
    }

    @Test
    fun `読み込み中で結果が無ければ読み込み中、条件があって結果が無ければ0件`() {
        val withCriteria = SearchCriteria(color = blue)
        assertEquals(SearchContent.LOADING, searchContentOf(state(withCriteria, isLoading = true)))
        assertEquals(SearchContent.EMPTY, searchContentOf(state(withCriteria)))
    }

    @Test
    fun `結果があれば、条件を外しても一覧を出す`() {
        val results = listOf(post("a"))

        assertEquals(SearchContent.LIST, searchContentOf(state(results = results)))
        assertEquals(SearchContent.LIST, searchContentOf(state(SearchCriteria(color = blue), results, isLoading = true)))
    }

    @Test
    fun `失敗で結果が無ければ、失敗の表示か、オフラインで失敗したときのオフラインの表示`() {
        val criteria = SearchCriteria(color = blue)

        assertEquals(SearchContent.ERROR, searchContentOf(state(criteria, error = AppError.PermissionDenied)))
        assertEquals(SearchContent.OFFLINE, searchContentOf(state(criteria, error = AppError.Network, offline = true)))
    }
}
