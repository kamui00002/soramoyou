// ⭐️ お気に入りの一覧の行き先と組み立て（android-favorites 要件 3.1〜3.4・7.6・8.10）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.PostDetailRoute
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom
import com.yoshidometoru.soramoyou.platform.ScreenName
import kotlinx.serialization.Serializable

/** 「私のお気に入りの空」の一覧。 */
@Serializable
data object FavoritesRoute

/**
 * お気に入りの一覧の行き先を、ログイン後のナビゲーションに足す。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * ViewModel は戻る履歴の 1 枚ごとに 1 つ（詳細から戻っても、回転しても残る）。作ると読み始めるので、お気に入りの書き込みが無効なビルドでは作らない。
 */
fun NavGraphBuilder.favoritesGraph(container: AppContainer, navController: NavHostController) {
    composable<FavoritesRoute> { entry ->
        ifFavoritesEnabled(container.writeGate) {
            val viewModel: FavoritesViewModel = viewModel(
                factory = viewModelFactory {
                    initializer {
                        FavoritesViewModel(
                            store = container.favorites.states,
                            repository = container.favorites.repository,
                            blockListRepository = container.blockListRepository,
                            analytics = container.analytics,
                            isOnline = container.networkMonitor.isOnline,
                            currentUid = container.currentUid,
                            blockedUsers = container.blockedUsers,
                            deletedPosts = container.deletedPosts.events,
                            scope = mainScope(),
                        )
                    }
                },
            )
            // 画面名は、戻る履歴の 1 枚ごとに 1 回だけ送る（回転・詳細からの戻りで送り直さない）
            var screenLogged by rememberSaveable { mutableStateOf(false) }
            LaunchedEffect(Unit) {
                if (!screenLogged) {
                    screenLogged = true
                    container.analytics.logScreen(ScreenName.FAVORITES)
                }
            }
            FavoritesScreen(
                viewModel = viewModel,
                onBack = { navController.popFrom(entry) },
                onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
            )
        }
    }
}
