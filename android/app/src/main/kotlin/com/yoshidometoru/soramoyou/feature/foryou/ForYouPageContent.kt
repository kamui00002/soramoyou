// ⭐️ 「あなた向け」のページの中身。「すべて」と同じ一覧の部品に、この状態を写して渡す（android-for-you 要件 6・8）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.feature.feed.FeedBody
import com.yoshidometoru.soramoyou.feature.feed.HomeTopCard
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark
import com.yoshidometoru.soramoyou.feature.moderation.ModerationMenuButton
import com.yoshidometoru.soramoyou.feature.moderation.ModerationSendingNotice
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 「あなた向け」のページ。ここからは読み始めない（隣のページは、めくりの途中で先に組み立てられるため）。
 *
 * @param active このページが選ばれているか。
 * @param bookmark カードの 🔖。失敗の知らせはホームが出すので、ここでは呼ばない。
 */
@Composable
internal fun ForYouPageContent(
    viewModel: ForYouViewModel,
    active: Boolean,
    bookmark: PostBookmark?,
    onOpenPost: (PostId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    // いいねは 2 つとも集める（サーバーの数が届いたときにも描き直すため）
    val liked by viewModel.liked.collectAsStateWithLifecycle()
    val likeCountOverrides by viewModel.likeCountOverrides.collectAsStateWithLifecycle()
    val moderation by viewModel.moderation.state.collectAsStateWithLifecycle()
    val listState = rememberForYouListState(viewModel, state.listNumber)

    Column(modifier = modifier.fillMaxSize()) {
        ModerationSendingNotice(moderation, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin))
        FeedBody(
            state = state.toFeedUiState(),
            authors = authors,
            isOnline = isOnline,
            likes = LikeDisplay(liked, likeCountOverrides, viewModel.canLike),
            onRefresh = viewModel::refresh,
            onLoadMore = viewModel::loadMore,
            onToggleLike = viewModel::toggleLike,
            onOpenPost = onOpenPost,
            moderationMenu = { post ->
                ModerationMenuButton(
                    actions = viewModel.moderation.actionsFor(post),
                    isOnline = isOnline,
                    sending = moderation.sending,
                    onReport = { viewModel.moderation.requestReport(post) },
                    onBlock = { viewModel.moderation.requestBlock(post) },
                )
            },
            topCards = if (showsPartialFailure(state)) {
                // 読み直しの間も出したままなので、続けて押して何度も読まないよう、ボタンだけを止める
                val canRetry = state.loading != ForYouLoading.HEAD
                listOf(HomeTopCard("forYouPartial") { PartialFailureCard(canRetry, onRetry = viewModel::refresh, modifier = it) })
            } else {
                emptyList()
            },
            bookmark = bookmark,
            content = forYouContentOf(state),
            empty = {
                EmptyContent(
                    message = stringResource(R.string.for_you_empty_title),
                    description = stringResource(forYouEmptyMessageRes(state.followsAny)),
                )
            },
            listState = listState,
            active = active,
        )
    }
}

/** 0 件のときの説明。フォローしているのに 0 件なら、フォローできていないように読めない文にする。 */
internal fun forYouEmptyMessageRes(followsAny: Boolean): Int =
    if (followsAny) R.string.for_you_empty_message_following else R.string.for_you_empty_message

/** 一覧の位置。ページが外れるときに覚え、戻ったら続きから。一覧が置き換わったら（[listNumber] が進んだら）先頭から。 */
@Composable
private fun rememberForYouListState(viewModel: ForYouViewModel, listNumber: Long): LazyListState {
    val listState = remember(viewModel, listNumber) {
        val position = viewModel.positionOf(listNumber)
        LazyListState(position.index, position.offset)
    }
    DisposableEffect(listState) {
        onDispose {
            viewModel.savePosition(listNumber, ForYouListPosition(listState.firstVisibleItemIndex, listState.firstVisibleItemScrollOffset))
        }
    }
    return listState
}

/** 一部を読めなかった知らせと再試行。[modifier] はカードの面。 */
@Composable
private fun PartialFailureCard(canRetry: Boolean, onRetry: () -> Unit, modifier: Modifier) {
    Column(
        modifier = modifier.fillMaxWidth().padding(DesignTokens.Spacing.cardPadding),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        Text(
            text = stringResource(R.string.for_you_partial_failed),
            style = MaterialTheme.typography.bodyMedium,
            textAlign = TextAlign.Center,
        )
        Button(onClick = onRetry, enabled = canRetry) { Text(stringResource(R.string.action_retry), textAlign = TextAlign.Center) }
    }
}
