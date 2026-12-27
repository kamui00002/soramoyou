// ⭐️ 下のタブ 5 つと、選んでいるタブ・出すかどうか・押したときの動きを決める純関数（組1。iOS: Views/MainTabView.swift:47-83 の Tab）
package com.yoshidometoru.soramoyou.feature.root

import androidx.annotation.StringRes
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.gallery.GalleryRoute
import com.yoshidometoru.soramoyou.feature.search.SearchRoute
import kotlin.reflect.KClass

/**
 * 下のタブ。並びは宣言の順で、iOS の `Tab` の順（MainTabView.swift:48-52）と同じ。
 *
 * [POST] だけは画面を切り替えるタブではなく、今の画面の上に全画面の投稿を開くボタンである（閉じると元のタブへ戻る）。
 *
 * @property labelRes タブの名前（iOS の `Tab.title`。MainTabView.swift:54-62）。
 */
internal enum class MainTab(@param:StringRes val labelRes: Int) {
    HOME(R.string.feed_title),
    GALLERY(R.string.gallery_title),
    POST(R.string.compose_title),
    SEARCH(R.string.search_title),
    PROFILE(R.string.profile_title),
}

/**
 * 下のタブを出さない行き先。
 * - 投稿の作成：全画面で開き、開いている間はタブを隠す（承認済みの仕様の 5）
 * - アカウントの削除：削除中は画面に留める決まり（AccountDeletionScreen の「戻る操作」）を、タブで抜けられないように保つ
 *
 * 出すかどうかを決めるのはこの集合だけ（バナーの [ROUTES_WITHOUT_BANNER] と同じ形）。
 */
internal val ROUTES_WITHOUT_TABS: Set<KClass<*>> = setOf(
    PostComposeRoute::class,
    AccountDeletionRoute::class,
)

/**
 * いまの行き先 [destination] で下のタブを出すか。[isRoute] は [showsBannerAt] と同じく「行き先がそのルートか」。
 * 行き先がまだ分からない（null）あいだは出さない（選んでいるタブを決められないため）。
 */
internal fun <D : Any> showsTabsAt(destination: D?, isRoute: (D, KClass<*>) -> Boolean): Boolean =
    destination != null && ROUTES_WITHOUT_TABS.none { route -> isRoute(destination, route) }

/**
 * 選んでいるタブ。戻る履歴に、どのタブの根があるか（[isInBackStack]）で決める。
 *
 * 今の行き先だけでは決めない。投稿詳細や他人のプロフィールは、どのタブからも開くためである。
 * タブを替えるときは根のグラフまで戻すので（[switchTab]）、戻る履歴にあるタブの根は 1 つだけ。
 * 例外は自分のプロフィールで、投稿詳細の投稿者から他のタブの上にも積まれる。そのため必ず最後に見る。
 */
internal fun selectedTabOf(isInBackStack: (KClass<*>) -> Boolean): MainTab = when {
    isInBackStack(FeedRoute::class) -> MainTab.HOME
    isInBackStack(GalleryRoute::class) -> MainTab.GALLERY
    isInBackStack(SearchRoute::class) -> MainTab.SEARCH
    else -> MainTab.PROFILE
}

/** タブを押したときの動き。 */
internal enum class TabPress {
    /** 何もしない。 */
    IGNORE,

    /** 今の画面の上に、投稿の作成を開く。 */
    OPEN_COMPOSE,

    /** そのタブへ切り替える（前に見ていた画面と送った位置に戻る）。 */
    SWITCH,

    /** 選んでいるタブの一番上の画面まで戻る。 */
    POP_TO_ROOT,
}

/**
 * [pressed] を押したときの動き。押した瞬間の戻る履歴から決める（描いたときの値を使うと、描き直す前の 2 回目の押下が古い値で決まる）。
 *
 * - 一番上がタブを出さない画面（投稿など）なら何もしない。投稿のボタンの素早い 2 回押しでは、2 回目のときに一番上がもう投稿なので、
 *   同じ画面を 2 枚積まない
 * - 選んでいるタブをもう一度押したら、一番上の画面へ戻る。ただし移り変わりの途中（[topIsResumed] が false）では何もしない。
 *   別のタブの素早い 2 回押しの 2 回目がこれに当たり、通すと、覚えていた画面まで捨ててしまう
 *
 * @param selected いま選んでいるタブ（[selectedTabOf]）。
 * @param showsTabs 戻る履歴の一番上が、タブを出す画面か（[showsTabsAt]）。
 * @param atTabRoot 戻る履歴に、いまの画面の 1 枚しか無いか。
 * @param topIsResumed いまの画面が RESUMED か（Navigation は、移り変わりが終わるまで STARTED に留める）。
 */
internal fun tabPressOf(
    pressed: MainTab,
    selected: MainTab,
    showsTabs: Boolean,
    atTabRoot: Boolean,
    topIsResumed: Boolean,
): TabPress = when {
    !showsTabs -> TabPress.IGNORE
    pressed == MainTab.POST -> TabPress.OPEN_COMPOSE
    pressed != selected -> TabPress.SWITCH
    !atTabRoot && topIsResumed -> TabPress.POP_TO_ROOT
    else -> TabPress.IGNORE
}

/** 端末の戻る操作で、アプリを閉じずにホームのタブへ移るか（ホームのほかのタブの、一番上の画面だけ）。 */
internal fun backGoesHome(selected: MainTab, atTabRoot: Boolean): Boolean = atTabRoot && selected != MainTab.HOME
