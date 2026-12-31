// ⭐️ 下のタブの切り替えと、選んでいるタブの読み取り（Navigation の側。判断は MainTab.kt の純関数）（組1）
package com.yoshidometoru.soramoyou.feature.root

import androidx.lifecycle.Lifecycle
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavHostController
import com.yoshidometoru.soramoyou.feature.gallery.GalleryRoute
import com.yoshidometoru.soramoyou.feature.search.SearchRoute
import kotlin.reflect.KClass

/** 選んでいるタブ（[selectedTabOf]）。NavHost がグラフを置いた後（行き先が分かった後）にだけ呼ぶ。 */
internal fun NavHostController.selectedTab(): MainTab = selectedTabOf { route -> isInBackStack(route) }

/**
 * 戻る履歴に、いまの画面の 1 枚しか無いか。[switchTab] が根のグラフまで戻すので、一番下の 1 枚はいつもタブの根で、
 * 1 枚しか無いならタブの一番上の画面にいる（previousBackStackEntry はグラフを飛ばして返す）。
 */
internal fun NavHostController.isAtTabRoot(): Boolean = previousBackStackEntry == null

/**
 * [route] の画面が戻る履歴にあるか。戻る履歴の一覧（currentBackStack）は公開の API ではないので、
 * 無ければ IllegalArgumentException を投げる getBackStackEntry で確かめる（Navigation 2.10.2 のソースで確認）。
 */
private fun NavHostController.isInBackStack(route: KClass<*>): Boolean =
    try {
        getBackStackEntry(route)
        true
    } catch (_: IllegalArgumentException) {
        false
    }

/**
 * [tab] へ切り替える。今のタブの画面と送った位置を保存し、前に [tab] を離れたときの画面があれば戻す。
 *
 * ⚠️ 戻す先は根のグラフ（graph.id）にする。よくある書き方の「開始の行き先（ホーム）まで」は使わない。何も積んでいないホームから
 * 別のタブへ移ると、ホームの保存先に空の印が残り、その印がある間はホームの保存が飛ばされるので、次にホームで開いた画面が
 * 切り替えで消える（Navigation 2.10.2 の executePopOperations で確認）。
 */
internal fun NavHostController.switchTab(tab: MainTab) {
    val root: Any = when (tab) {
        MainTab.HOME -> FeedRoute
        MainTab.GALLERY -> GalleryRoute
        MainTab.SEARCH -> SearchRoute
        MainTab.PROFILE -> ProfileRoute()
        MainTab.POST -> return // 投稿は切り替えるタブではない（pressTab が上に開く）
    }
    navigate(root) {
        popUpTo(graph.id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

/** タブ [tab] が押された。動きは、押した瞬間の戻る履歴から [tabPressOf] で決める。 */
internal fun NavHostController.pressTab(tab: MainTab) {
    val top = currentBackStackEntry ?: return
    val press = tabPressOf(
        pressed = tab,
        selected = selectedTab(),
        showsTabs = showsTabsAt(top.destination) { current, route -> current.hasRoute(route) },
        atTabRoot = isAtTabRoot(),
        topIsResumed = top.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED),
    )
    when (press) {
        TabPress.IGNORE -> Unit
        TabPress.OPEN_COMPOSE -> navigateFrom(top, PostComposeRoute)
        TabPress.SWITCH -> switchTab(tab)
        TabPress.POP_TO_ROOT -> popToTabRoot()
    }
}

/** ほかのタブの一番上での端末の戻る操作：ホームのタブへ移る。描き直す前に 2 回目が来ても、もうホームなので何もしない。 */
internal fun NavHostController.goHomeFromTabRoot() {
    if (backGoesHome(selectedTab(), isAtTabRoot())) switchTab(MainTab.HOME)
}

/**
 * タブの一番上の画面まで戻す。行き先を名指しで戻す形は使わない。プロフィールのタブの中で、自分のプロフィールがもう 1 枚
 * 積まれていると（投稿詳細の投稿者から開く）、上の 1 枚で止まるため。
 */
private fun NavHostController.popToTabRoot() {
    while (!isAtTabRoot()) {
        if (!popBackStack()) return
    }
}
