// ⭐️ 「反応してくれた人」の行き先と組み立て（android-reacted-users 条件 1・5・19・21）
package com.yoshidometoru.soramoyou.feature.reaction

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
import com.yoshidometoru.soramoyou.feature.root.UserProfileRoute
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom
import kotlinx.serialization.Serializable

/** 「反応してくれた人」の一覧。 */
@Serializable
data object ReactedUsersRoute

/**
 * 「反応してくれた人」の行き先を、ログイン後のナビゲーションに足す。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * ViewModel は戻る履歴の 1 枚ごとに 1 つ（行からプロフィールを開いて戻っても、回転しても残り、読み直さない）。
 * ログアウトでは、ログイン中だけの ViewModelStoreOwner が捨てる（SignedInNavHost）。
 */
fun NavGraphBuilder.reactionGraph(container: AppContainer, navController: NavHostController) {
    composable<ReactedUsersRoute> { entry ->
        val viewModel: ReactedUsersViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    ReactedUsersViewModel(
                        repository = container.reactedUsersRepository,
                        followRepository = container.followRepository,
                        followStateStore = container.followStateStore,
                        blockListRepository = container.blockListRepository,
                        authorProfiles = container.authorProfileCache,
                        writeGate = container.writeGate,
                        analytics = container.analytics,
                        isOnline = container.networkMonitor.isOnline,
                        currentUid = container.currentUid,
                        blockedUsers = container.blockedUsers,
                        scope = mainScope(),
                    )
                }
            },
        )
        // 画面名は、戻る履歴の 1 枚ごとに 1 回だけ送る（回転・プロフィールからの戻りで送り直さない）
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                viewModel.onScreenShown()
            }
        }
        ReactedUsersScreen(
            viewModel = viewModel,
            onBack = { navController.popFrom(entry) },
            onOpenProfile = { uid -> navController.navigateFrom(entry, UserProfileRoute(uid.value)) },
        )
    }
}
