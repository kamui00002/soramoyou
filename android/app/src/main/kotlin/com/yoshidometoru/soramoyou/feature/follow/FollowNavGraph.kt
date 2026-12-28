// ⭐️ フォロワー一覧・フォロー中一覧の行き先と組み立て（Android のフォロー。要件 3.4・3.5・9.10）
package com.yoshidometoru.soramoyou.feature.follow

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
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.UserProfileRoute
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.feature.root.navigateFrom
import com.yoshidometoru.soramoyou.feature.root.popFrom
import kotlinx.serialization.Serializable

/**
 * フォロワー一覧かフォロー中一覧のルート。自分の一覧も他人の一覧も、これ 1 つで開く。
 *
 * @property kind 一覧の種類。Navigation が型の名前から読み直すので、[FollowListKind] は難読化で名前を変えない（@Keep）。
 * @property uid 一覧の持ち主。
 */
@Serializable
data class FollowListRoute(val kind: FollowListKind, val uid: String)

/**
 * フォローの一覧の行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * ViewModel は戻る履歴の 1 枚ごとに 1 つ（行からプロフィールを開いて戻っても、回転しても残る）。
 * ログアウトでは、ログイン中だけの ViewModelStoreOwner が捨てる（SignedInNavHost）。
 */
fun NavGraphBuilder.followGraph(container: AppContainer, navController: NavHostController) {
    composable<FollowListRoute> { entry ->
        val route = entry.toRoute<FollowListRoute>()
        val viewModel: FollowListViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    FollowListViewModel(
                        route.kind,
                        Uid(route.uid),
                        container.followRepository,
                        container.followStateStore,
                        container.blockListRepository,
                        container.profileRepository,
                        container.writeGate,
                        container.analytics,
                        container.networkMonitor.isOnline,
                        container.currentUid,
                        container.blockedUsers,
                        mainScope(),
                    )
                }
            },
        )
        // 画面名とイベント「一覧を開いた」は、戻る履歴の 1 枚ごとに 1 回だけ送る（回転・行のプロフィールからの戻りで送り直さない）
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                viewModel.onScreenShown()
            }
        }
        FollowListScreen(
            viewModel = viewModel,
            self = container.currentUid(),
            onBack = { navController.popFrom(entry) },
            // 自分の行は画面の側で押せなくしてあるので、開くのは他人のプロフィールだけ
            onOpenProfile = { uid -> navController.navigateFrom(entry, UserProfileRoute(uid.value)) },
        )
    }
}
