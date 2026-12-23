// ⭐️ ギャラリーの画面：探索ヘッダー・グリッド／モザイク／ランキングの一覧・続きの読み込み・引っ張って更新・空と失敗とオフラインの表示（iOS: Views/GalleryView.swift）
package com.yoshidometoru.soramoyou.feature.gallery

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.lazy.staggeredgrid.itemsIndexed
import androidx.compose.foundation.lazy.staggeredgrid.rememberLazyStaggeredGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette

/** 末尾からこの件数以内の項目が見えたら、続きを読む（正方形・モザイクは 1 行に 3〜5 枚なので、2 行分より少し先に読み始める）。 */
private const val LOAD_MORE_THRESHOLD = 6

/** ランキングの一覧の幅の上限（iPad のように広い画面で、1 位のカードが画面を占領しないように。iOS: RankingListView.maxContentWidth）。 */
private val RANKING_MAX_CONTENT_WIDTH = 640.dp

/** 画面からの操作の入口。 */
internal data class GalleryActions(
    val onRefresh: () -> Unit,
    val onLoadMore: () -> Unit,
    val onSelectTimeOfDay: (TimeOfDay) -> Unit,
    val onSelectSkyType: (SkyType) -> Unit,
    val onSelectSort: (GallerySortOrder) -> Unit,
    val onSelectColor: (String) -> Unit,
    val onToggleShuffle: () -> Unit,
    val onToggleLayout: () -> Unit,
)

/**
 * ギャラリーの画面（下のタブの 2 つ目）。状態は [viewModel] が持つ。
 *
 * 引数 [viewModel] は組2 で足した（ホームの FeedRoute と同じく、ViewModel は GalleryNavGraph が作って渡す）。
 *
 * @param onOpenPost 投稿の詳細を開く。
 */
@Composable
fun GalleryScreen(onOpenPost: (PostId) -> Unit, viewModel: GalleryViewModel, modifier: Modifier = Modifier) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    val actions = remember(viewModel) {
        GalleryActions(
            onRefresh = viewModel::refresh,
            onLoadMore = viewModel::loadMore,
            onSelectTimeOfDay = viewModel::selectTimeOfDay,
            onSelectSkyType = viewModel::selectSkyType,
            onSelectSort = viewModel::setSortOrder,
            onSelectColor = viewModel::selectColor,
            onToggleShuffle = viewModel::toggleShuffle,
            onToggleLayout = viewModel::toggleLayoutMode,
        )
    }
    GalleryScreenContent(state, authors, isOnline, actions, onOpenPost, modifier)
}

/**
 * 状態から画面を作る（取得の判断は ViewModel が持つ。表示の分け方は [galleryContentOf]）。
 *
 * 探索ヘッダーは、一覧のときは一覧の先頭の項目として一緒に流れる（横向きや文字を大きくした画面で、ヘッダーだけで画面が埋まって
 * 写真が見えなくならないように。iOS は上に固定）。読み込み中・空・失敗のときは、状態の表示の上に出して、条件を変えられるようにする。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GalleryScreenContent(
    state: GalleryUiState,
    authors: Map<Uid, AuthorDisplay>,
    isOnline: Boolean,
    actions: GalleryActions,
    onOpenPost: (PostId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val scrolls = rememberGalleryHeaderScrolls()
    val header: @Composable () -> Unit = {
        GalleryExploreHeader(
            state = state,
            actions = actions,
            scrolls = scrolls,
            modifier = Modifier.fillMaxWidth().padding(horizontal = DesignTokens.Spacing.md, vertical = DesignTokens.Spacing.sm),
        )
    }
    Column(modifier = modifier.fillMaxSize()) {
        Text(
            text = stringResource(R.string.gallery_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        )
        // 引っ張って更新の表示は、投稿があるときの読み直しだけに出す（投稿が無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = state.isRefreshing && state.posts.isNotEmpty(),
            onRefresh = actions.onRefresh,
            modifier = Modifier.fillMaxSize(),
        ) {
            when (galleryContentOf(state)) {
                GalleryContent.LIST -> GalleryList(state, authors, actions, onOpenPost, header)
                GalleryContent.LOADING -> StateWithHeader(header) { LoadingContent(it) }
                GalleryContent.ERROR -> StateWithHeader(header) {
                    ErrorContent(
                        onRetry = actions.onRefresh,
                        message = stringResource(feedErrorMessageRes(requireNotNull(state.error))),
                        modifier = it,
                    )
                }
                GalleryContent.OFFLINE -> StateWithHeader(header) { OfflineContent(isOnline = isOnline, onRetry = actions.onRefresh, modifier = it) }
                GalleryContent.EMPTY -> StateWithHeader(header) { EmptyContent(message = emptyMessage(state.selection), modifier = it) }
            }
        }
    }
}

/** 空のときの文言（題と説明を 1 つの文にまとめる。EmptyContent は 1 つの文しか受けない）。 */
@Composable
private fun emptyMessage(selection: GallerySelection): String {
    val period = selection.rankingPeriod
    val title: String
    val message: String
    when (galleryEmptyKindOf(selection)) {
        GalleryEmptyKind.RANKING -> {
            title = stringResource(R.string.gallery_ranking_empty_title, stringResource(rankingWindowRes(requireNotNull(period))))
            message = stringResource(R.string.gallery_ranking_empty_message)
        }
        GalleryEmptyKind.FILTERED -> {
            title = stringResource(R.string.gallery_filtered_empty_title)
            message = stringResource(R.string.gallery_filtered_empty_message)
        }
        GalleryEmptyKind.PLAIN -> {
            title = stringResource(R.string.gallery_empty_title)
            message = stringResource(R.string.gallery_empty_message)
        }
    }
    return "$title\n$message"
}

/**
 * 状態の表示（読み込み中・空・失敗・オフライン）の上に探索ヘッダーを出す。ヘッダーが高くなる（横向き・文字を大きくした）ときは、
 * 画面の半分までにして、その中で縦に送れるようにする（状態の表示が見えなくならないように）。
 */
@Composable
private fun StateWithHeader(header: @Composable () -> Unit, content: @Composable (Modifier) -> Unit) {
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        // Column の中では外側の maxHeight を受け手なしで読めない（レイアウトの範囲の決まり）ので、先に受けておく
        val headerMaxHeight = maxHeight / 2
        Column(modifier = Modifier.fillMaxSize()) {
            Box(modifier = Modifier.heightIn(max = headerMaxHeight).verticalScroll(rememberScrollState())) { header() }
            content(Modifier.weight(1f))
        }
    }
}

/**
 * 投稿の一覧。正方形のグリッド・モザイク・ランキングの 3 つの並べ方を、1 つの縦の段組みで出す（並べ方を替えても送った位置を保つため）。
 * 末尾付近が見えたら続きを読む。末尾には、続きの読み込み中・失敗と再試行・続きなしを出す。
 */
@Composable
private fun GalleryList(
    state: GalleryUiState,
    authors: Map<Uid, AuthorDisplay>,
    actions: GalleryActions,
    onOpenPost: (PostId) -> Unit,
    header: @Composable () -> Unit,
) {
    val configuration = LocalConfiguration.current
    val columnCount = galleryColumnCount(configuration.screenWidthDp, configuration.screenHeightDp)
    val period = state.selection.rankingPeriod
    val mosaic = state.layoutMode == GalleryLayoutMode.MOSAIC
    val entries = remember(state.posts, state.currentRanking) { rankingDisplayEntries(state.posts, state.currentRanking) }

    val gridState = rememberLazyStaggeredGridState()
    val nearEnd by remember {
        derivedStateOf {
            // 項目がまだ 1 つも配置されていない間（作った直後・戻った直後）は、末尾が見えたことにしない
            val info = gridState.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            info.totalItemsCount > 0 && last >= info.totalItemsCount - 1 - LOAD_MORE_THRESHOLD
        }
    }
    // 件数が増えた・読み込みが終わったときにも判定し直す（末尾が見えたままでも続きを読む。0 件の先読みを上限で止めたときの経路）。
    // 失敗の後は自動で読み直さない（再試行のボタンを押したときだけ）
    LaunchedEffect(nearEnd, state.posts.size, state.isLoadingMore, state.isRefreshing) {
        if (nearEnd && state.error == null) actions.onLoadMore()
    }

    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        // 並べ方ごとの段数・間隔・横の余白（iOS: グリッド 2pt・モザイク 4pt・ランキングは 2 列で md と sm）
        val cells: StaggeredGridCells
        val verticalSpacing: Dp
        val horizontalSpacing: Dp
        val sidePadding: Dp
        when {
            period != null -> {
                cells = StaggeredGridCells.Fixed(2)
                verticalSpacing = DesignTokens.Spacing.md
                horizontalSpacing = DesignTokens.Spacing.sm
                // 幅の上限より画面が広いとき（タブレット）は、中央に寄せる
                sidePadding = maxOf(DesignTokens.Spacing.md, (maxWidth - RANKING_MAX_CONTENT_WIDTH) / 2)
            }
            mosaic -> {
                cells = StaggeredGridCells.Fixed(columnCount)
                verticalSpacing = MOSAIC_SPACING
                horizontalSpacing = MOSAIC_SPACING
                sidePadding = MOSAIC_SPACING
            }
            else -> {
                cells = StaggeredGridCells.Fixed(columnCount)
                verticalSpacing = GRID_SPACING
                horizontalSpacing = GRID_SPACING
                sidePadding = 0.dp
            }
        }
        // 余白は contentPadding で付ける（0 にして写真ごとに付けると、段組みで左右の列の写真の幅が不ぞろいになるため。
        // 打ち消すのはヘッダーだけ。ランキングの説明文は、この余白だけを持つので、カードの左端とそろう）
        LazyVerticalStaggeredGrid(
            columns = cells,
            modifier = Modifier.fillMaxSize(),
            state = gridState,
            contentPadding = PaddingValues(start = sidePadding, end = sidePadding),
            verticalItemSpacing = verticalSpacing,
            horizontalArrangement = Arrangement.spacedBy(horizontalSpacing),
        ) {
            // 横の余白（sidePadding）は写真・カードのためのもの。ヘッダーは並べ方を替えても同じ位置・同じ幅に出すので、余白の分だけ外へ広げて打ち消す
            item(key = "header", contentType = "header", span = StaggeredGridItemSpan.FullLine) {
                Box(modifier = Modifier.bleedHorizontally(sidePadding)) { header() }
            }
            if (period != null) {
                item(key = "caption", contentType = "caption", span = StaggeredGridItemSpan.FullLine) { RankingCaption(period) }
                // 1 件目は横幅いっぱい、2・3 件目は 2 列、4 件目以降は 1 行ずつ（2 件しか無いときは右側を空けたままにする）
                itemsIndexed(
                    entries,
                    key = { _, entry -> galleryPostKey(entry.postId) },
                    span = { index, _ -> if (index == 1 || index == 2) StaggeredGridItemSpan.SingleLane else StaggeredGridItemSpan.FullLine },
                ) { index, entry ->
                    val author = authors[entry.post.userId]
                    val open = { onOpenPost(entry.postId) }
                    when {
                        index == 0 -> RankingChampionCard(entry, author, open)
                        index <= 2 -> RankingRunnerUpCard(entry, author, open)
                        else -> RankingListRow(entry, author, open)
                    }
                }
            } else {
                items(state.posts, key = { galleryPostKey(it.postId) }) { post ->
                    PhotoCell(
                        post = post,
                        aspectRatio = if (mosaic) thumbnailAspectRatio(post) else 1f,
                        rounded = mosaic,
                        onClick = { onOpenPost(post.postId) },
                    )
                }
            }
            item(key = "footer", contentType = "footer", span = StaggeredGridItemSpan.FullLine) {
                GalleryFooter(state, ranking = period != null, onRetry = actions.onLoadMore)
            }
        }
    }
}

/**
 * 左右に [amount] ずつ外へ広げて測り、置く位置は左へ [amount] ずらす（親の contentPadding を打ち消す）。親から見た幅は変えない。
 * 親が幅を決めているとき（一覧の全幅の項目）だけに使う。
 */
private fun Modifier.bleedHorizontally(amount: Dp): Modifier = layout { measurable, constraints ->
    val bleed = amount.roundToPx()
    val width = constraints.maxWidth + bleed * 2
    val placeable = measurable.measure(constraints.copy(minWidth = width, maxWidth = width))
    layout(constraints.maxWidth, placeable.height) { placeable.place(-bleed, 0) }
}

/** 正方形グリッドの写真の間（iOS: 2pt）。 */
private val GRID_SPACING = 2.dp

/** モザイクの写真の間と左右の余白（iOS: 4pt）。 */
private val MOSAIC_SPACING = 4.dp

/**
 * グリッド／モザイクの写真 1 枚。押すと投稿の詳細を開く。複数枚の投稿には「n枚」の札を付ける。
 * TalkBack には「空の写真」と複数枚の札を読ませる（押せるボタンとして）。
 *
 * ⚠️ iOS が編集設定のある投稿に付ける印（slider.horizontal.3）は、PostView が編集設定を持たないので出せない。
 */
@Composable
private fun PhotoCell(post: PostView, aspectRatio: Float, rounded: Boolean, onClick: () -> Unit) {
    val description = stringResource(R.string.detail_photo_description)
    val badge = LocalSkyPalette.current.photoBadge
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(aspectRatio)
            .clip(if (rounded) RoundedCornerShape(DesignTokens.Radius.sm) else RoundedCornerShape(0.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        AsyncImage(
            model = post.coverImage.listUrl,
            contentDescription = description,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
        if (post.hasMultipleImages) {
            Surface(
                shape = RoundedCornerShape(DesignTokens.Radius.sm),
                color = badge.scrim,
                contentColor = badge.text,
                modifier = Modifier.align(Alignment.TopEnd).padding(DesignTokens.Spacing.xs),
            ) {
                Text(
                    text = stringResource(R.string.feed_image_count, post.images.size),
                    style = MaterialTheme.typography.labelSmall,
                    modifier = Modifier.padding(horizontal = DesignTokens.Spacing.xs, vertical = 2.dp),
                )
            }
        }
    }
}

/**
 * 一覧の末尾。続きの読み込み中・失敗と再試行・続きなし（ランキングは「上位30件まで」）を出す。
 * StateContents の 4 つは一覧の中に置けない（StateContents.kt の注記）ので、素の部品で書く。
 */
@Composable
private fun GalleryFooter(state: GalleryUiState, ranking: Boolean, onRetry: () -> Unit) {
    val error = state.error
    Column(
        modifier = Modifier.fillMaxWidth().padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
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
            state.reachedEnd && state.posts.isNotEmpty() -> Text(
                text = if (ranking) {
                    stringResource(R.string.gallery_ranking_limit, RankingAggregator.RANKING_LIMIT)
                } else {
                    stringResource(R.string.feed_reached_end)
                },
                style = MaterialTheme.typography.bodySmall,
                textAlign = TextAlign.Center,
            )
        }
    }
}
