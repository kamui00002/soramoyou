// ⭐️ ホームの「すべて／あなた向け」の差し込み口。部品を組み立てて、ホームの題の下を包む（android-for-you 要件 1・8）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.repository.DefaultForYouRepository
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.feed.HomeFeedFrame
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark
import com.yoshidometoru.soramoyou.feature.moderation.ModerationDialogs
import com.yoshidometoru.soramoyou.feature.root.mainScope

/**
 * ホームの題の下を包み、切り替えを足す口。null を返すと、ホームは「すべて」だけの形に戻る（公開した後に取り下げるときの手段）。
 *
 * @param bookmark カードに出す 🔖（「すべて」と同じ物）。知らせ（notice）はホームが出すので、ここでは呼ばない。
 */
@Composable
internal fun forYouHomeFrame(container: AppContainer, bookmark: PostBookmark?, onOpenPost: (PostId) -> Unit): HomeFeedFrame? {
    val viewModel: ForYouViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                ForYouViewModel(
                    DefaultForYouRepository(
                        container.firestoreReader,
                        container.followRepository,
                        container.postDocumentReader,
                        container.reportUnreadableDocument,
                    ),
                    container.authorProfileCache,
                    container.likeStateStore,
                    container.writeGate,
                    container.analytics,
                    container.networkMonitor.isOnline,
                    container.authRepository.session,
                    mainScope(),
                    container.moderationRepository,
                    container.blockedUsers,
                    container.deletedPosts.events,
                    container.followEdits,
                    container.favorites.shownPosts,
                )
            }
        },
    )
    // 開いた・タブや上の画面から戻った・アプリに戻ったことと、外れたことを伝える（見えている間だけ読むため）
    LifecycleResumeEffect(viewModel) {
        viewModel.onHomeResumed()
        onPauseOrDispose { viewModel.onHomePaused() }
    }
    val currentBookmark by rememberUpdatedState(bookmark)
    val currentOnOpenPost by rememberUpdatedState(onOpenPost)
    // 描き直しのたびに別の物を返すと、ホームの中身が毎回作り直しの対象になるので、同じ物を返す
    return remember(viewModel) {
        { allFeed -> ForYouHomeFrame(viewModel, currentBookmark, { currentOnOpenPost(it) }, allFeed) }
    }
}

/** 切り替えと 2 つのページ、「あなた向け」の通報とブロックのダイアログ（側が変わっても消えないよう、ページの外に置く）。 */
@Composable
private fun ForYouHomeFrame(
    viewModel: ForYouViewModel,
    bookmark: PostBookmark?,
    onOpenPost: (PostId) -> Unit,
    allFeed: @Composable (Modifier) -> Unit,
) {
    val selected by viewModel.selected.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val moderation by viewModel.moderation.state.collectAsStateWithLifecycle()
    HomeFeedPager(
        selected = selected,
        notice = if (selected == HomeFeedSegment.FOR_YOU) forYouNoticeOf(state) else null,
        onPressed = viewModel::onSegmentPressed,
        onSettled = viewModel::onPageSettled,
    ) { segment ->
        when (segment) {
            HomeFeedSegment.ALL -> allFeed(Modifier)
            HomeFeedSegment.FOR_YOU -> ForYouPageContent(viewModel, active = selected == segment, bookmark, onOpenPost)
        }
    }
    ModerationDialogs(moderation, viewModel.moderation.handlers)
}
