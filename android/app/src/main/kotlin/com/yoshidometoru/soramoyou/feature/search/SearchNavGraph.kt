// ⭐️ 検索とタグ詳細の行き先の組み立て（組1。中身は組2）
package com.yoshidometoru.soramoyou.feature.search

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
import androidx.navigation.toRoute
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.favorites.FavoriteSource
import com.yoshidometoru.soramoyou.feature.favorites.favoriteBookmark
import com.yoshidometoru.soramoyou.feature.root.PostDetailRoute
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom
import com.yoshidometoru.soramoyou.platform.ScreenName

/**
 * 検索とタグ詳細の行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * 各画面の ViewModel は戻る履歴の 1 枚ごとに 1 つ（下のタブを切り替えても、詳細から戻っても、回転しても残る）。
 * ログアウトでは、ログイン中だけの ViewModelStoreOwner が捨てる（SignedInNavHost）。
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
        val viewModel: SearchViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    SearchViewModel(
                        DefaultSearchRepository(container.firestoreReader, container.postDocumentReader, container.analytics),
                        container.blockListRepository,
                        container.authorProfileCache,
                        container.likeStateStore,
                        container.writeGate,
                        container.analytics,
                        container.networkMonitor.isOnline,
                        container.authRepository.session,
                        mainScope(),
                        container.blockedUsers,
                        container.deletedPosts.events,
                    )
                }
            },
        )
        SearchScreen(
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
            viewModel = viewModel,
        )
    }
    composable<TagDetailRoute> { entry ->
        val tag = entry.toRoute<TagDetailRoute>().tag
        val viewModel: TagDetailViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    TagDetailViewModel(
                        tag,
                        DefaultTagFeedRepository(container.firestoreReader, container.postDocumentReader, container.reportUnreadableDocument),
                        container.blockListRepository,
                        container.authorProfileCache,
                        container.likeStateStore,
                        container.writeGate,
                        container.analytics,
                        container.networkMonitor.isOnline,
                        container.authRepository.session,
                        mainScope(),
                        container.blockedUsers,
                        container.tagFollowRepository,
                        container.deletedPosts.events,
                        container.favorites.shownPosts,
                    )
                }
            },
        )
        // 画面名とイベント「タグ詳細を開いた」は、戻る履歴の 1 枚ごとに 1 回だけ送る（回転・投稿の詳細からの戻りで送り直さない）。
        // iOS は画面を開くたびに送る（TagDetailView.swift:118-122）。ここは入口が詳細だけで、開くたびに新しい 1 枚になるので同じ数になる
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                viewModel.onScreenShown()
            }
        }
        TagDetailScreen(
            tag = tag,
            bookmark = favoriteBookmark(container, FavoriteSource.TAG_DETAIL),
            onBack = { navController.popFrom(entry) },
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
            viewModel = viewModel,
        )
    }
}
