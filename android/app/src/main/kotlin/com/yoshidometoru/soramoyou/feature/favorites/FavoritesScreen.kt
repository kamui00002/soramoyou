// ⭐️ 「私のお気に入りの空」の画面：3 列の格子と末尾・状態の表示・見せる設定の文・読み上げ（android-favorites 要件 3・4・5・6・8）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.follow.FollowNoticeDialog
import com.yoshidometoru.soramoyou.feature.profile.PROFILE_GRID_COLUMNS
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull

/** 格子の末尾に出すもの。「表示できない空がN件あります」は、これとは別に、その下へ出す。 */
internal enum class FavoritesFooter { NONE, LOADING, MORE_FAILED, STALLED }

internal fun favoritesFooterOf(state: FavoritesUiState): FavoritesFooter = when {
    state.isLoadingMore -> FavoritesFooter.LOADING
    state.moreError != null -> FavoritesFooter.MORE_FAILED
    state.stalled -> FavoritesFooter.STALLED
    else -> FavoritesFooter.NONE
}

/** 「続きを読み込めませんでした」が、格子の末尾か状態の表示に出ているか。 */
internal fun showsLoadMoreFailed(state: FavoritesUiState): Boolean = when (favoritesContentOf(state)) {
    FavoritesContent.GRID -> favoritesFooterOf(state) == FavoritesFooter.MORE_FAILED
    FavoritesContent.NONE_MORE_FAILED -> true
    else -> false
}

/**
 * 見える空が無いときの文とボタン。
 *
 * @property description 見出しに添える文。null なら出さない。
 * @property loadMoreLabel 続きを読むボタンの文。null なら出さない。
 */
internal data class FavoritesEmptyTexts(
    @param:StringRes val title: Int,
    @param:StringRes val description: Int? = null,
    @param:StringRes val loadMoreLabel: Int? = null,
)

/** 見える空が無いときの文。格子・読み込み中・全面の失敗とオフラインは、ほかの部品で出すので null。 */
internal fun favoritesEmptyTextsOf(content: FavoritesContent): FavoritesEmptyTexts? = when (content) {
    FavoritesContent.GRID, FavoritesContent.LOADING, FavoritesContent.OFFLINE, FavoritesContent.ERROR -> null
    FavoritesContent.NONE_MORE_FAILED ->
        FavoritesEmptyTexts(R.string.favorites_none_visible, R.string.favorites_load_more_failed, R.string.action_retry)
    FavoritesContent.NONE_HAS_MORE ->
        FavoritesEmptyTexts(R.string.favorites_none_visible, R.string.favorites_has_more, R.string.favorites_load_more)
    FavoritesContent.NONE_UNAVAILABLE -> FavoritesEmptyTexts(R.string.favorites_none_visible, R.string.favorites_unavailable_count)
    FavoritesContent.NONE_HIDDEN -> FavoritesEmptyTexts(R.string.favorites_none_visible)
    FavoritesContent.EMPTY -> FavoritesEmptyTexts(R.string.favorites_empty_title, R.string.favorites_empty_message)
}

/** フォロワーに見えているかの文。見せていないとき・まだ読んでいないときは null。 */
@StringRes
internal fun visibilityMessageOf(visibility: FollowerVisibility): Int? = when (visibility) {
    FollowerVisibility.ON -> R.string.favorites_visible_to_followers
    FollowerVisibility.FAILED -> R.string.favorites_visibility_unknown
    FollowerVisibility.OFF, FollowerVisibility.UNKNOWN_YET -> null
}

/**
 * 「私のお気に入りの空」の画面。上に戻る・題、その下に [favoritesContentOf] で決めた表示を出す。
 * 画面名は、行き先の側が戻る履歴の 1 枚ごとに 1 回送る（ここでは送らない）。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FavoritesScreen(viewModel: FavoritesViewModel, onBack: () -> Unit, onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    val visibilityMessage = visibilityMessageOf(state.visibility)?.let { stringResource(it) }
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(R.string.favorites_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier
                .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm)
                .semantics { heading() },
        )
        // 格子と状態の表示は入れ替わり、格子の末尾は見えるまで作られないので、読み上げはその外に置く
        FavoritesAnnouncement(visibilityMessage)
        FavoritesAnnouncement(if (showsLoadMoreFailed(state)) stringResource(R.string.favorites_load_more_failed) else null)
        // 引っ張って更新の表示は、見える空があるときの読み直しだけに出す（無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = state.isRefreshing && state.visible.isNotEmpty(),
            onRefresh = viewModel::refresh,
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) {
            if (favoritesContentOf(state) == FavoritesContent.GRID) {
                FavoritesGrid(state, visibilityMessage, onLoadMore = viewModel::loadMore, onOpenPost = onOpenPost)
            } else {
                StateWithVisibility(visibilityMessage) { stateModifier ->
                    FavoritesState(state, isOnline, onRefresh = viewModel::refresh, onLoadMore = viewModel::loadMore, modifier = stateModifier)
                }
            }
        }
    }
    state.notice?.let {
        FollowNoticeDialog(
            title = stringResource(R.string.follow_list_refresh_failed_title),
            message = stringResource(feedErrorMessageRes(it)),
            onDismiss = viewModel::dismissNotice,
        )
    }
}

/** 見える空の格子。先頭に見せる設定の文、末尾に [FavoritesGridFooter] を、3 列ぶんの幅で出す。末尾付近が見えたら [onLoadMore] を呼ぶ。 */
@Composable
private fun FavoritesGrid(state: FavoritesUiState, visibilityMessage: String?, onLoadMore: () -> Unit, onOpenPost: (PostId) -> Unit) {
    val gridState = rememberLazyGridState()
    val currentState by rememberUpdatedState(state)
    val currentOnLoadMore by rememberUpdatedState(onLoadMore)
    LaunchedEffect(gridState) {
        snapshotFlow {
            val info = gridState.layoutInfo
            // 空が増えた直後は、配置がまだ前の数のまま。その間に「末尾が見えた」とみなして、余分に読まない
            val total = currentState.visible.size + ITEMS_AROUND_POSTS
            val lastVisible = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            total.takeIf { info.totalItemsCount == total && shouldLoadMoreAtEnd(currentState, lastVisible, total) }
        }.filterNotNull().collect { currentOnLoadMore() }
    }
    LazyVerticalGrid(columns = GridCells.Fixed(PROFILE_GRID_COLUMNS), state = gridState, modifier = Modifier.fillMaxSize()) {
        // 文が無い間も項目は置く。後から足すと、格子は今の先頭の空の位置を保つので、文が画面の上に隠れる。高さ 0 も避ける
        item(key = "visibility", span = { GridItemSpan(maxLineSpan) }) {
            Box(Modifier.heightIn(min = 1.dp)) { visibilityMessage?.let { VisibilityMessage(it) } }
        }
        items(state.visible, key = { "post:${it.postId.value}" }) { post -> FavoriteTile(post, onClick = { onOpenPost(post.postId) }) }
        // 末尾の表示は、必ず 1 項目にまとめる（分けると「末尾から 9 件以内」の判定がずれる）
        item(key = "footer", span = { GridItemSpan(maxLineSpan) }) { FavoritesGridFooter(state, onLoadMore) }
    }
}

/** 格子の、空のほかの項目の数（見せる設定の文と、末尾の表示）。 */
private const val ITEMS_AROUND_POSTS = 2

/** 空 1 件の正方形の写真。画像だけのボタンなので「投稿を開く」と読ませる。 */
@Composable
private fun FavoriteTile(post: PostView, onClick: () -> Unit) {
    val description = stringResource(R.string.profile_open_post)
    AsyncImage(
        model = post.coverImage.listUrl,
        contentDescription = null,
        contentScale = ContentScale.Crop,
        modifier = Modifier
            .padding(1.dp)
            .aspectRatio(1f)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
    )
}

/** 格子の末尾。続きの読み込み中・失敗と再試行・「続きを読み込む」のどれか 1 つと、その下に表示できない空の件数。 */
@Composable
private fun FavoritesGridFooter(state: FavoritesUiState, onLoadMore: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        when (favoritesFooterOf(state)) {
            FavoritesFooter.NONE -> Unit
            FavoritesFooter.LOADING -> {
                CircularProgressIndicator()
                Text(stringResource(R.string.state_loading), style = MaterialTheme.typography.bodySmall)
            }
            FavoritesFooter.MORE_FAILED -> {
                Text(stringResource(R.string.favorites_load_more_failed), textAlign = TextAlign.Center)
                Button(onClick = onLoadMore) { Text(stringResource(R.string.action_retry)) }
            }
            FavoritesFooter.STALLED -> Button(onClick = onLoadMore) { Text(stringResource(R.string.favorites_load_more)) }
        }
        if (state.unavailableCount > 0) {
            Text(
                text = stringResource(R.string.favorites_unavailable_count, state.unavailableCount),
                style = MaterialTheme.typography.bodySmall,
                textAlign = TextAlign.Center,
            )
        }
    }
}

/** 見える空が無いときの表示。どれも空いている場所いっぱいに広がり、中で縦に送れる（だから引っ張って更新できる）。 */
@Composable
private fun FavoritesState(state: FavoritesUiState, isOnline: Boolean, onRefresh: () -> Unit, onLoadMore: () -> Unit, modifier: Modifier) {
    when (val content = favoritesContentOf(state)) {
        FavoritesContent.GRID -> Unit // 呼ぶ側が格子を出す
        FavoritesContent.LOADING -> LoadingContent(modifier)
        FavoritesContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = onRefresh, modifier = modifier)
        FavoritesContent.ERROR ->
            ErrorContent(onRetry = onRefresh, modifier = modifier, message = stringResource(feedErrorMessageRes(requireNotNull(state.error))))
        FavoritesContent.NONE_MORE_FAILED,
        FavoritesContent.NONE_HAS_MORE,
        FavoritesContent.NONE_UNAVAILABLE,
        FavoritesContent.NONE_HIDDEN,
        FavoritesContent.EMPTY,
        -> {
            val texts = requireNotNull(favoritesEmptyTextsOf(content))
            EmptyContent(
                modifier = modifier,
                message = stringResource(texts.title),
                // 件数を使わない文に渡しても、何も変わらない
                description = texts.description?.let { stringResource(it, state.unavailableCount) },
                action = texts.loadMoreLabel?.let { label -> { Button(onClick = onLoadMore) { Text(stringResource(label)) } } },
            )
        }
    }
}

/**
 * 状態の表示の上に、見せる設定の文を置く。文が高いとき（横向き・大きな文字）は、場所の半分までにして、その中で縦に送る
 * （ProfileScreen の StateWithHeader と同じ形。状態の表示は、縦に送る親の中には置けない）。
 */
@Composable
private fun StateWithVisibility(message: String?, content: @Composable (Modifier) -> Unit) {
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val messageMaxHeight = maxHeight / 2
        Column(modifier = Modifier.fillMaxSize()) {
            if (message != null) {
                Box(Modifier.heightIn(max = messageMaxHeight).verticalScroll(rememberScrollState())) { VisibilityMessage(message) }
            }
            content(Modifier.weight(1f))
        }
    }
}

/** 見せる設定の文。変えられるように見える操作は付けない（Android では変えられない）。 */
@Composable
private fun VisibilityMessage(message: String) {
    Text(
        text = message,
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm),
    )
}

/**
 * [message] に変わったことを読み上げる、目に見えない部品。文が変わったときに読まれるように、文が無い間も置いておく。
 * 大きさ 0 の部品は読まれないので 1dp にする。文が無い間は説明を付けない（空の文は、何も読まない止まり所になる）。
 * 読み終わる頃に文を外す（残すと、目に見える同じ文と合わせて二重に読まれる）。
 * 画面を組み立てた時点の文は読まない（詳細から戻る・回転するたびに読まないため）。
 */
@Composable
private fun FavoritesAnnouncement(message: String?) {
    var previous by remember { mutableStateOf(message) }
    var announced by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(message) {
        announced = null
        if (message == previous) return@LaunchedEffect
        previous = message
        if (message == null) return@LaunchedEffect
        // 画面の部品が入れ替わるのと同時に出すと、知らせが届かないことがある
        delay(ANNOUNCEMENT_DELAY_MS)
        announced = message
        delay(ANNOUNCEMENT_HOLD_MS)
        announced = null
    }
    val text = announced
    Box(
        Modifier.size(1.dp).semantics {
            liveRegion = LiveRegionMode.Polite
            if (text != null) contentDescription = text
        },
    )
}

private const val ANNOUNCEMENT_DELAY_MS = 500L
private const val ANNOUNCEMENT_HOLD_MS = 5_000L
