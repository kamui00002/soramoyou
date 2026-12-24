// ⭐️ ギャラリーの行き先の組み立て（組1。中身は組2）
package com.yoshidometoru.soramoyou.feature.gallery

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
import com.yoshidometoru.soramoyou.platform.ScreenName

/**
 * ギャラリーの行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・popFrom を通す（SignedInNavHostSourceTest が見る）。
 */
fun NavGraphBuilder.galleryGraph(container: AppContainer, navController: NavHostController) {
    composable<GalleryRoute> { entry ->
        // ViewModel は、ホームと同じくログイン中だけの ViewModelStoreOwner の下に、戻る履歴の 1 枚ごとに作る。
        // 回転・ダークモードの切り替え・詳細から戻る・タブの行き来では作り直さない（選んだ条件・並び・取得済みの一覧を保つ）
        val viewModel: GalleryViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    GalleryViewModel(
                        repository = DefaultGalleryRepository(
                            container.firestoreReader,
                            container.postDocumentReader,
                            container.postReadRepository,
                            container.analytics,
                        ),
                        blockListRepository = container.blockListRepository,
                        authorProfileCache = container.authorProfileCache,
                        analytics = container.analytics,
                        isOnline = container.networkMonitor.isOnline,
                        session = container.authRepository.session,
                        scope = mainScope(),
                        blockedUsers = container.blockedUsers.events,
                        deletedPosts = container.deletedPosts.events,
                        createdPosts = container.createdPosts.events,
                    )
                }
            },
        )
        // 画面名は、ホームと同じく戻る履歴の 1 枚ごとに 1 回だけ送る（回転・戻り・タブの行き来では送り直さない）。
        // iOS はタブを切り替えるたびに送る（MainTabView.swift:130-133）ので、数を比べるときの差になる
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                container.analytics.logScreen(ScreenName.GALLERY)
            }
        }
        GalleryScreen(
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
            viewModel = viewModel,
        )
    }
}
