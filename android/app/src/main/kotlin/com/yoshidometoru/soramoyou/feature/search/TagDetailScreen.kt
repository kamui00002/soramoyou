// ⭐️ タグ詳細の画面：そのハッシュタグの投稿の一覧・引っ張って更新・末尾で続き・状態ごとの表示（iOS: Views/TagDetailView.swift）
package com.yoshidometoru.soramoyou.feature.search

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark
import com.yoshidometoru.soramoyou.feature.feed.PostCard
import com.yoshidometoru.soramoyou.feature.feed.feedContentOf
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.follow.FollowButton
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowFailureDialog
import com.yoshidometoru.soramoyou.feature.follow.FollowLoadFailedNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowNoticeDialog
import com.yoshidometoru.soramoyou.feature.follow.FollowOfflineNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowTargetKind
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/** 末尾からこの件数以内の投稿が見えたら、続きを読む（フィードと同じ）。 */
private const val LOAD_MORE_THRESHOLD = 3

/** 題の高さの上限（画面の高さに対する割合）。 */
private const val TITLE_MAX_HEIGHT_FRACTION = 0.4f

/**
 * タグ詳細の画面。上に戻る・題（`#タグ`）、その下に [FeedContent] で決めた表示を出す。
 * 状態は [viewModel] が持つので、回転・詳細からの戻りで失わず、読み直さない。
 *
 * タグのフォロー（iOS は右上のボタン）は題の下に置く。一覧とは別に動くので、一覧が読み込み中・0 件・失敗でも使える。
 *
 * エミュレータ（API 36）で確かめたこと：開いた直後の問い合わせが 1 回だけであること。
 * ⚠️ 未検証：描画の細部・スクロールでの続きの取得・引っ張って更新の手触り・実機・TalkBack。
 *
 * @param tag `#` を含まないタグ（そのままの文字。空・とても長い・記号でも、題は折り返して出す）。
 * @param onOpenPost 投稿の詳細を開く。
 * @param bookmark カードに出す 🔖。null なら出さない。
 */
@Composable
fun TagDetailScreen(
    tag: String,
    onBack: () -> Unit,
    onOpenPost: (PostId) -> Unit,
    viewModel: TagDetailViewModel,
    modifier: Modifier = Modifier,
    bookmark: PostBookmark? = null,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    // いいねは 2 つとも集める（サーバーの数が届いたときにも描き直すため）
    val liked by viewModel.liked.collectAsStateWithLifecycle()
    val likeCountOverrides by viewModel.likeCountOverrides.collectAsStateWithLifecycle()
    TagDetailBody(
        tag = tag,
        state = state,
        authors = authors,
        isOnline = isOnline,
        likes = LikeDisplay(liked, likeCountOverrides, viewModel.canLike),
        onBack = onBack,
        onRefresh = viewModel::refresh,
        onLoadMore = viewModel::loadMore,
        onToggleLike = viewModel::toggleLike,
        onOpenPost = onOpenPost,
        followControls = { TagFollowControls(tag, viewModel.tagFollow, isOnline) },
        bookmark = bookmark,
        modifier = modifier,
    )
}

/** タグのフォローのボタンと、読めなかったとき・オフラインの案内と、上限・失敗の知らせ。使えないビルドと未ログインでは何も出さない。 */
@Composable
private fun TagFollowControls(tag: String, controller: TagFollowController, isOnline: Boolean) {
    val follow by controller.state.collectAsStateWithLifecycle()
    val notice by controller.notice.collectAsStateWithLifecycle()
    if (follow == FollowButtonState.Hidden) return
    Column(modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin)) {
        FollowButton(
            state = follow,
            kind = FollowTargetKind.TAG,
            name = tag,
            isOnline = isOnline,
            onSetFollowing = controller::setFollowing,
        )
        if (follow == FollowButtonState.Unavailable) FollowLoadFailedNotice(isOnline, controller::retry)
        FollowOfflineNotice(isOnline)
    }
    when (val shown = notice) {
        null -> Unit
        TagFollowNotice.LimitReached -> FollowNoticeDialog(
            title = null,
            message = stringResource(R.string.tag_follow_limit, TextLimits.FOLLOWED_TAGS_MAX),
            onDismiss = controller::dismissNotice,
        )
        is TagFollowNotice.Failed -> FollowFailureDialog(shown.text, onDismiss = controller::dismissNotice)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TagDetailBody(
    tag: String,
    state: FeedUiState,
    authors: Map<Uid, AuthorDisplay>,
    isOnline: Boolean,
    likes: LikeDisplay,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onLoadMore: () -> Unit,
    onToggleLike: (PostView) -> Unit,
    onOpenPost: (PostId) -> Unit,
    followControls: @Composable () -> Unit,
    bookmark: PostBookmark?,
    modifier: Modifier = Modifier,
) {
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        // 題。タグは他人が書いた文字なので、長くても記号でも折り返して全部出す。とても長いタグが一覧の場所を押しつぶさないよう、
        // 題の高さは画面の 4 割までにし、越えた分は題の中で縦に送る
        val maxTitleHeight = LocalConfiguration.current.screenHeightDp.dp * TITLE_MAX_HEIGHT_FRACTION
        Text(
            text = stringResource(R.string.tag_detail_title, tag),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier
                .heightIn(max = maxTitleHeight)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm)
                .semantics { heading() },
        )
        followControls()
        // 引っ張って更新の表示は、投稿があるときの読み直しだけに出す（投稿が無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = state.isRefreshing && state.posts.isNotEmpty(),
            onRefresh = onRefresh,
            modifier = Modifier.fillMaxSize(),
        ) {
            when (feedContentOf(state)) {
                FeedContent.LOADING -> LoadingContent()
                FeedContent.ERROR -> ErrorContent(onRetry = onRefresh, message = stringResource(feedErrorMessageRes(requireNotNull(state.error))))
                FeedContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = onRefresh)
                FeedContent.EMPTY -> EmptyContent(message = stringResource(R.string.tag_detail_empty, tag))
                FeedContent.LIST -> TagPostList(state, authors, likes, onLoadMore, onToggleLike, onOpenPost, bookmark)
            }
        }
    }
    bookmark?.notice?.invoke()
}

/** 投稿の一覧。末尾付近が見えたら [onLoadMore] を呼ぶ。末尾には、続きの読み込み中と、続きの失敗と再試行を出す。 */
@Composable
private fun TagPostList(
    state: FeedUiState,
    authors: Map<Uid, AuthorDisplay>,
    likes: LikeDisplay,
    onLoadMore: () -> Unit,
    onToggleLike: (PostView) -> Unit,
    onOpenPost: (PostId) -> Unit,
    bookmark: PostBookmark?,
) {
    val listState = rememberLazyListState()
    val nearEnd by remember {
        derivedStateOf {
            // 項目がまだ 1 つも配置されていない間（作った直後・戻った直後）は、末尾が見えたことにしない
            val info = listState.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            info.totalItemsCount > 0 && last >= info.totalItemsCount - 1 - LOAD_MORE_THRESHOLD
        }
    }
    // 件数が増えた・読み込みが終わったときにも判定し直す（末尾が見えたままでも続きを読む。0 件の先読みを上限で止めたときの経路）。
    // 失敗の後は自動で読み直さない（再試行のボタンを押したときだけ）
    LaunchedEffect(nearEnd, state.posts.size, state.isLoadingMore, state.isRefreshing) {
        if (nearEnd && state.error == null) onLoadMore()
    }
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = DesignTokens.Spacing.screenMargin, end = DesignTokens.Spacing.screenMargin),
    ) {
        // 上の余白はカード側に付ける（フィードと同じ。一覧の設定で付けると、TalkBack が通り過ぎたカードに止まる）
        itemsIndexed(state.posts, key = { _, post -> "post:${post.postId.value}" }) { index, post ->
            PostCard(
                post = post,
                author = authors[post.userId],
                likes = likes,
                onToggleLike = { onToggleLike(post) },
                onClick = { onOpenPost(post.postId) },
                // iOS のタグ詳細のカードに「…」のメニューは無い
                moderationMenu = {},
                modifier = Modifier.padding(top = if (index == 0) DesignTokens.Spacing.sm else DesignTokens.Spacing.lg),
                bookmark = bookmark?.let { { it.button(post) } },
            )
        }
        item(key = "footer") { TagListFooter(state, onRetry = onLoadMore, modifier = Modifier.padding(top = DesignTokens.Spacing.lg)) }
    }
}

/** 一覧の末尾。読み込み中の印と、続きの失敗の文と再試行。 */
@Composable
private fun TagListFooter(state: FeedUiState, onRetry: () -> Unit, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        val error = state.error
        when {
            state.isLoadingMore -> {
                CircularProgressIndicator()
                Text(stringResource(R.string.state_loading), style = MaterialTheme.typography.bodySmall)
            }
            error != null -> {
                Text(
                    text = stringResource(if (state.failedWhileOffline) R.string.offline_title else feedErrorMessageRes(error)),
                    textAlign = TextAlign.Center,
                )
                Button(onClick = onRetry) { Text(stringResource(R.string.action_retry)) }
            }
        }
    }
}
