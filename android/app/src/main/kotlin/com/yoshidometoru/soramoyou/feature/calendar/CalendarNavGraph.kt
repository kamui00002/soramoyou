// ⭐️ 空カレンダーの行き先の組み立て（組1。中身は組2）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.PostDetailRoute
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom

/**
 * 空カレンダーの行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * @param container 組2 が、この画面の ViewModel に渡す部品を取る。
 */
fun NavGraphBuilder.calendarGraph(container: AppContainer, navController: NavHostController) {
    composable<SkyCalendarRoute> { entry ->
        SkyCalendarScreen(
            onBack = { navController.popFrom(entry) },
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
        )
    }
}
