// ⭐️ ホームとプロフィールに差し込む、カレンダーの仲間の部品（連続日数・過去の今日・空カレンダーの入口）の口
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.mainScope

/*
 * どれも「いま出すもの」を返す。出すものが無ければ null を返し、置く側は場所も作らない（空の項目を一覧に足すと、読み上げの件数が変わる）。
 * 読み込みはこの関数の中で行う（ホーム・プロフィールの 1 枚が出ている間ずっと合成に入っているので、出すものが無くても動く）。
 * 返す中身が受け取る Modifier は、置く側のカードの面（ガラス）。ガラスの部品はこのファイルから参照できないので
 * （ScreenStyleSourceTest）、カードの根にそのまま付ける。
 */

/**
 * ホームの一番上の「◯日連続」（iOS: Views/Components/SkyStreakChipView.swift）。続いているときだけ返す。
 *
 * 連続日数と過去の今日は、同じ ViewModel（ホームの戻る履歴の 1 枚に 1 つ）を共有し、自分の投稿を 1 回だけ読んで両方を出す
 * （[CalendarHomeViewModel.onHomeShown]）。押したら `streak_chip_tapped` を送ってから、空図鑑を開く。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenZukan 押したとき。空図鑑を開く（iOS と同じ）。
 */
@Composable
internal fun streakHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenZukan: () -> Unit,
): (@Composable (Modifier) -> Unit)? {
    val viewModel = rememberCalendarHomeViewModel(container, refreshCount)
    val state by viewModel.state.collectAsStateWithLifecycle()
    val streak = state.streak
    if (streak.currentStreak <= 0) return null
    return { modifier ->
        StreakCard(
            streak = streak,
            onClick = {
                viewModel.onStreakChipTapped()
                onOpenZukan()
            },
            modifier = modifier,
        )
    }
}

/**
 * ホームの「◯年前の今日の空」（iOS: Views/OnThisDayCardView.swift）。同じ月日の過去の投稿があるときだけ返す。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenPost 押したとき。その投稿の詳細を開く。
 */
@Composable
internal fun onThisDayHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenPost: (PostId) -> Unit,
): (@Composable (Modifier) -> Unit)? {
    val viewModel = rememberCalendarHomeViewModel(container, refreshCount)
    val state by viewModel.state.collectAsStateWithLifecycle()
    val memories = state.memories
    if (memories.isEmpty()) return null
    return { modifier -> OnThisDayCard(memories = memories, onOpenPost = onOpenPost, modifier = modifier) }
}

/** 自分のプロフィールの「空カレンダーを見る」（iOS: Views/ProfileView.swift:439-459）。見出しのカードの下に置く。 */
@Composable
internal fun skyCalendarProfileEntry(onOpenCalendar: () -> Unit): (@Composable (Modifier) -> Unit)? =
    { modifier ->
        ProfileEntryCard(icon = CalendarIcon, label = stringResource(R.string.calendar_open), onClick = onOpenCalendar, modifier = modifier)
    }

/**
 * ホームの 2 枚のカードが共有する ViewModel を取り、ホームが出たとき・更新の回数が増えたときに読ませる。
 * 2 つの口が同じ呼び出し（同じ鍵）で取るので、ホームの戻る履歴の 1 枚の中で同じ 1 つになり、同じ回数は 1 回だけ読む。
 * 回転・詳細から戻る・タブの行き来では ViewModel が残り、回数も同じなので、読み直さない。
 * ただし、ホームがまた前に出たとき（ON_RESUME）は、日付が変わっていれば計算だけをやり直し、前の読み込みが失敗していたときだけ読み直す
 * （2 つの口から続けて呼ばれても、読むのは 1 回。[CalendarHomeViewModel.onResumed]）。
 */
@Composable
private fun rememberCalendarHomeViewModel(container: AppContainer, refreshCount: Int): CalendarHomeViewModel {
    val viewModel: CalendarHomeViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                CalendarHomeViewModel(
                    source = DefaultOwnCalendarPostsSource(container.firestoreReader, container.postDocumentReader, container.analytics),
                    analytics = container.analytics,
                    session = container.authRepository.session,
                    scope = mainScope(),
                    createdPosts = container.createdPosts.events,
                    deletedPosts = container.deletedPosts.events,
                )
            }
        },
    )
    LaunchedEffect(viewModel, refreshCount) { viewModel.onHomeShown(refreshCount) }
    // 夜をまたいで戻ったときに、「◯日連続」と「◯年前の今日」を今日の日付に合わせる（今日のおすすめの ON_RESUME と同じ口）
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.onResumed() }
    return viewModel
}
