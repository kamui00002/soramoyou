// ⭐️ 下のタブの、選んでいるタブ・出すかどうか・押したときの動きを決める純関数の単体テスト（組1）
package com.yoshidometoru.soramoyou.feature.root

import com.yoshidometoru.soramoyou.feature.calendar.SkyCalendarRoute
import com.yoshidometoru.soramoyou.feature.favorites.FavoritesRoute
import com.yoshidometoru.soramoyou.feature.follow.FollowListRoute
import com.yoshidometoru.soramoyou.feature.gallery.GalleryRoute
import com.yoshidometoru.soramoyou.feature.reaction.ReactedUsersRoute
import com.yoshidometoru.soramoyou.feature.search.SearchRoute
import com.yoshidometoru.soramoyou.feature.search.TagDetailRoute
import com.yoshidometoru.soramoyou.feature.search.tagDetailRouteOf
import com.yoshidometoru.soramoyou.feature.zukan.SkyZukanRoute
import com.yoshidometoru.soramoyou.ui.UiTextSources
import kotlin.reflect.KClass
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * 期待は、本体の集合や順番から計算せずに表へ直接書く（本体を壊したときに期待も一緒に動かないように。BackdropTest と同じ）。
 * 行き先はルートの型そのもので表す。戻る履歴は、下から順に並べたルートの型の列で表す。
 * Navigation との配線は MainTabNavigationSourceTest が見る。実際の切り替えは端末で確かめる。
 */
class MainTabTest {

    @Test
    fun `タブの並びと名前は、4番目（iOSは空を仰ぐ・Androidは検索）のほかはiOSのタブと同じ`() {
        // iOS は 4 番目を「空を仰ぐ」に替え、検索をギャラリーの虫めがねへ移した。Android には「空を仰ぐ」が無いので、4 番目は検索のまま。
        // iOS の `enum Tab: Int` の宣言の順（数の小さい順）と、title の文字
        val source = UiTextSources.iosSource("Views/MainTabView.swift")
        val order = Regex("""case (\w+) = (\d)\n""").findAll(source).sortedBy { it.groupValues[2] }.map { it.groupValues[1] }.toList()
        assertEquals(listOf("home", "gallery", "post", "skyGaze", "profile"), order, "iOS のタブの並びが違うか、読めていない")
        assertEquals(listOf("home", "gallery", "post", "search", "profile"), MainTab.entries.map { it.name.lowercase() })

        val titles = UiTextSources.switchReturns(source, "title")
        val sameAsIos = mapOf(
            "home" to "feed_title",
            "gallery" to "gallery_title",
            "post" to "compose_title",
            "profile" to "profile_title",
        )
        val strings = UiTextSources.readStrings()
        assertEquals(titles, sameAsIos.mapValues { (_, name) -> strings[name] } + ("skyGaze" to "空を仰ぐ"))
        assertEquals("検索", strings["search_title"])
    }

    @Test
    fun `選んでいるタブは、戻る履歴にあるタブの根で決める（詳細や他人のプロフィールをどこから開いても、元のタブのまま）`() {
        val table: List<Pair<List<KClass<*>>, MainTab>> = listOf(
            listOf(FeedRoute::class) to MainTab.HOME,
            listOf(FeedRoute::class, PostDetailRoute::class, UserProfileRoute::class) to MainTab.HOME,
            listOf(GalleryRoute::class) to MainTab.GALLERY,
            listOf(GalleryRoute::class, PostDetailRoute::class) to MainTab.GALLERY,
            listOf(SearchRoute::class) to MainTab.SEARCH,
            listOf(SearchRoute::class, PostDetailRoute::class, TagDetailRoute::class) to MainTab.SEARCH,
            listOf(ProfileRoute::class) to MainTab.PROFILE,
            listOf(ProfileRoute::class, SettingsRoute::class, BlockListRoute::class) to MainTab.PROFILE,
            // 投稿詳細から自分のプロフィールを開いても、タブは替わらない
            listOf(FeedRoute::class, PostDetailRoute::class, ProfileRoute::class) to MainTab.HOME,
            listOf(GalleryRoute::class, PostDetailRoute::class, ProfileRoute::class) to MainTab.GALLERY,
            listOf(SearchRoute::class, PostDetailRoute::class, ProfileRoute::class) to MainTab.SEARCH,
            listOf(ProfileRoute::class, PostDetailRoute::class, ProfileRoute::class) to MainTab.PROFILE,
        )

        val mismatches = table.mapNotNull { (stack, expected) ->
            val actual = selectedTabOf { it in stack }
            if (actual == expected) null else "${stack.map { it.simpleName }}：期待 $expected・実際 $actual"
        }
        assertEquals(emptyList(), mismatches)
    }

    @Test
    fun `タブを出さないのは、投稿の作成・アカウントの削除・行き先が未定のときだけ`() {
        val table: Map<KClass<*>?, Boolean> = mapOf(
            null to false,
            PostComposeRoute::class to false,
            AccountDeletionRoute::class to false,
            FeedRoute::class to true,
            GalleryRoute::class to true,
            SearchRoute::class to true,
            ProfileRoute::class to true,
            PostDetailRoute::class to true,
            UserProfileRoute::class to true,
            ProfileEditRoute::class to true,
            SettingsRoute::class to true,
            BlockListRoute::class to true,
            FeedbackRoute::class to true,
            TagDetailRoute::class to true,
            SkyCalendarRoute::class to true,
            SkyZukanRoute::class to true,
            FollowListRoute::class to true,
            FavoritesRoute::class to true,
            ReactedUsersRoute::class to true,
        )
        assertEquals(table, table.keys.associateWith { destination -> showsTabsAt(destination) { current, route -> current == route } })
    }

    private fun press(
        pressed: MainTab,
        selected: MainTab = MainTab.HOME,
        showsTabs: Boolean = true,
        atTabRoot: Boolean = true,
        topIsResumed: Boolean = true,
    ): TabPress = tabPressOf(pressed, selected, showsTabs, atTabRoot, topIsResumed)

    @Test
    fun `ほかのタブを押したら切り替える（移り変わりの途中でも、上に画面が開いていても）`() {
        assertEquals(TabPress.SWITCH, press(MainTab.GALLERY))
        assertEquals(TabPress.SWITCH, press(MainTab.PROFILE, atTabRoot = false))
        assertEquals(TabPress.SWITCH, press(MainTab.SEARCH, topIsResumed = false))
        assertEquals(TabPress.SWITCH, press(MainTab.HOME, selected = MainTab.PROFILE))
    }

    @Test
    fun `選んでいるタブをもう一度押したら一番上へ戻り、もう一番上なら何もしない`() {
        assertEquals(TabPress.POP_TO_ROOT, press(MainTab.HOME, atTabRoot = false))
        assertEquals(TabPress.IGNORE, press(MainTab.HOME, atTabRoot = true))
    }

    @Test
    fun `ほかのタブの素早い2回押しの2回目は何もしない（覚えていた画面を捨てない）`() {
        // 1 回目：ホームからギャラリーへ。前に開いていた詳細が戻り、移り変わりの間は RESUMED にならない
        assertEquals(TabPress.SWITCH, press(MainTab.GALLERY, selected = MainTab.HOME))
        // 2 回目：もうギャラリーが選ばれていて、上に詳細がある
        assertEquals(TabPress.IGNORE, press(MainTab.GALLERY, selected = MainTab.GALLERY, atTabRoot = false, topIsResumed = false))
    }

    @Test
    fun `投稿のボタンの素早い2回押しで、投稿を2枚積まない`() {
        assertEquals(TabPress.OPEN_COMPOSE, press(MainTab.POST))
        assertEquals(TabPress.OPEN_COMPOSE, press(MainTab.POST, selected = MainTab.GALLERY, atTabRoot = false))
        // 2 回目：一番上がもう投稿（タブを出さない画面）
        assertEquals(TabPress.IGNORE, press(MainTab.POST, showsTabs = false, atTabRoot = false, topIsResumed = false))
    }

    @Test
    fun `タブを出さない画面が一番上なら、描き直す前に届いたどのタブの押下も無視する`() {
        MainTab.entries.forEach { tab -> assertEquals(TabPress.IGNORE, press(tab, showsTabs = false, atTabRoot = false), "$tab") }
    }

    @Test
    fun `端末の戻る操作でホームへ移るのは、ホームのほかのタブの一番上だけ`() {
        val expected = mapOf(
            MainTab.HOME to false,
            MainTab.GALLERY to true,
            MainTab.SEARCH to true,
            MainTab.PROFILE to true,
        )
        // 投稿は選んでいるタブにならない（selectedTabOf が返さない）ので、表に入れない
        assertEquals(expected, expected.keys.associateWith { backGoesHome(it, atTabRoot = true) })
        expected.keys.forEach { assertEquals(false, backGoesHome(it, atTabRoot = false), "$it の途中の画面") }
    }

    @Test
    fun `空のタグではタグ詳細を開かず、ほかのタグは変えずに渡す`() {
        assertNull(tagDetailRouteOf(""))
        assertNull(tagDetailRouteOf(" "))
        assertEquals(TagDetailRoute("Sky/空"), tagDetailRouteOf("Sky/空"))
    }
}
