// ⭐️ 検索とタグ詳細の行き先の組み立て（組1。中身は組2）
package com.yoshidometoru.soramoyou.feature.search

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import androidx.navigation.toRoute
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.PostDetailRoute
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom
import com.yoshidometoru.soramoyou.platform.ScreenName

/**
 * 検索とタグ詳細の行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 */
fun NavGraphBuilder.searchGraph(container: AppContainer, navController: NavHostController) {
    composable<SearchRoute> { entry ->
        // 画面名は、ホームと同じく戻る履歴の 1 枚ごとに 1 回だけ送る（iOS はタブを切り替えるたび：MainTabView.swift:130-133）
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                container.analytics.logScreen(ScreenName.SEARCH)
            }
        }
        SearchScreen(onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) })
    }
    composable<TagDetailRoute> { entry ->
        TagDetailScreen(
            tag = entry.toRoute<TagDetailRoute>().tag,
            onBack = { navController.popFrom(entry) },
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
        )
    }
}
