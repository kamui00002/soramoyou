// ⭐️ 空図鑑の行き先の組み立てと、プロフィールに置く入口
package com.yoshidometoru.soramoyou.feature.zukan

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.calendar.DefaultOwnCalendarPostsSource
import com.yoshidometoru.soramoyou.feature.calendar.ProfileEntryCard
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.feature.root.popFrom

/**
 * 空図鑑の行き先を、ログイン後のナビゲーションに足す。作りは空カレンダー（calendarGraph）と同じで、
 * ViewModel は戻る履歴の 1 枚に 1 つ、画面名「空図鑑」は 1 枚ごとに 1 回だけ送る（印は rememberSaveable）。
 * `sky_zukan_viewed` は、読み込みに成功した後に ViewModel が送る。プロセスの復元の後は、画面名は送り直さないが、
 * ViewModel は作り直して読み直すので、`sky_zukan_viewed` はもう 1 回出る（2 つの数を比べるときは、この分がずれる）。
 */
fun NavGraphBuilder.zukanGraph(container: AppContainer, navController: NavHostController) {
    composable<SkyZukanRoute> { entry ->
        val viewModel: SkyZukanViewModel = viewModel(
            factory = viewModelFactory {
                initializer {
                    SkyZukanViewModel(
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
        // 開いたまま日付が変わっても、画面がまた前に出たときに今日へ追いつく（読み直しはしない）
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.onResumed() }
        var screenLogged by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (!screenLogged) {
                screenLogged = true
                viewModel.onScreenShown()
            }
        }
        SkyZukanScreen(
            state = state,
            isOnline = isOnline,
            onRetry = viewModel::retry,
            onBack = { navController.popFrom(entry) },
        )
    }
}

/** 自分のプロフィールの「空図鑑を見る」（iOS: Views/ProfileView.swift）。空カレンダーの入口の上に置く。 */
@Composable
internal fun skyZukanProfileEntry(onOpenZukan: () -> Unit): (@Composable (Modifier) -> Unit)? =
    { modifier -> ProfileEntryCard(icon = BookIcon, label = stringResource(R.string.zukan_open), onClick = onOpenZukan, modifier = modifier) }
