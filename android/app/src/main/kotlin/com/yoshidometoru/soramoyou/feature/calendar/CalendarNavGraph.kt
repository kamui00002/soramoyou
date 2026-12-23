// ⭐️ 空カレンダーの行き先の組み立て
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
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

/**
 * 空カレンダーの行き先を、ログイン後のナビゲーション（SignedInNavHost の NavHost）に足す。SignedInNavHost から 1 行で呼ぶ。
 * 開く・戻るは守りの [navigateFrom]・[popFrom] を通す（SignedInNavHostSourceTest が見る）。
 *
 * ViewModel はこの戻る履歴の 1 枚に 1 つ（ホームの [com.yoshidometoru.soramoyou.feature.root.FeedRoute] と同じ作り方）。
 * 読み込みは作ったときの 1 回で、回転・詳細から戻る・タブの行き来では読み直さない。
 * 画面を開いた記録（`sky_calendar_viewed` と画面名「空カレンダー」）は、戻る履歴の 1 枚ごとに 1 回だけ送る
 * （印は rememberSaveable。回転・ダークモードの切り替え・詳細からの戻りで送り直さない。ホーム・ギャラリーと同じ形）。
 * iOS は画面を開くたびに送る（SkyCalendarDiaryView.swift:97-115）ので、数を比べるときの差になる。
 */
fun NavGraphBuilder.calendarGraph(container: AppContainer, navController: NavHostController) {
    composable<SkyCalendarRoute> { entry ->
        val viewModel: SkyCalendarViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    SkyCalendarViewModel(
                        source = DefaultOwnCalendarPostsSource(container.firestoreReader, container.postDocumentReader, container.analytics),
                        analytics = container.analytics,
                        isOnline = container.networkMonitor.isOnline,
                        session = container.authRepository.session,
                        scope = mainScope(),
                        createdPosts = container.createdPosts.events,
                        deletedPosts = container.deletedPosts.events,
                    )
                }
            },
        )
        val state by viewModel.state.collectAsStateWithLifecycle()
        val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
        val today by viewModel.today.collectAsStateWithLifecycle()
        // 開いたまま日付が変わっても、画面がまた前に出たときに「今日」へ追いつく（読み直しはしない）
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.onResumed() }
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                viewModel.onScreenShown()
            }
        }
        SkyCalendarScreen(
            state = state,
            today = today,
            isOnline = isOnline,
            onRetry = viewModel::retry,
            onBack = { navController.popFrom(entry) },
            onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId.value)) },
        )
    }
}
