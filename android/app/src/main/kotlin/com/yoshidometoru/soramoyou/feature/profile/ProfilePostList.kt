// ⭐️ プロフィールの投稿の一覧：グリッド表示とリスト表示の切り替え、続きの読み込みの判定、リストの 1 件の見た目
package com.yoshidometoru.soramoyou.feature.profile

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette

/** グリッドの列の数（iOS のプロフィールの投稿の格子と同じ 3 列）。 */
internal const val PROFILE_GRID_COLUMNS = 3

/** グリッドで、末尾からこの件数以内の投稿が見えたら続きを読む（フィードの 3 件に、1 行の列の数を掛けた数）。 */
internal const val GRID_LOAD_MORE_THRESHOLD = 3 * PROFILE_GRID_COLUMNS

/** リストで、末尾からこの件数以内の投稿が見えたら続きを読む（フィードと同じ 3 件）。 */
internal const val LIST_LOAD_MORE_THRESHOLD = 3

/**
 * 投稿の並べ方。最初はグリッド（iOS の ProfileView の displayMode の初期値と同じ）。
 * 切り替えるのは見せ方だけで、投稿の並びと件数・読み込みの状態は変えない（読み直さない）。
 * 画面を戻ってきても保つため、画面の側が rememberSaveable で持つ（enum は Bundle に入る）。
 */
internal enum class ProfileDisplayMode {
    GRID,
    LIST,
    ;

    /** 押したあとの並べ方（iOS：`displayMode == .grid ? .list : .grid`）。 */
    fun toggled(): ProfileDisplayMode = if (this == GRID) LIST else GRID

    /**
     * 切り替えのボタンに出す文言。今と逆の並べ方の名前で、押すと起こることを表す
     * （iOS：グリッドのときは「リスト表示」、リストのときは「グリッド表示」）。
     */
    @get:StringRes
    val switchLabelRes: Int
        get() = if (this == GRID) R.string.profile_show_list else R.string.profile_show_grid
}

/**
 * 末尾の近くまで見えているか。[lastVisibleIndex] は見えている最後の項目の位置（見えるものが無いときは -1）、
 * [totalItemsCount] は末尾の表示の項目を含む項目の数。
 * まだ測っていない間（総数 0）は近くとしない。並べ方を切り替えた直後の最初の組み立てで、続きを読んでしまわないため
 * （測り終わると判定し直すので、短い一覧の続きは読まれる）。
 * 式の出どころ：以前の PostGrid の判定式（`last >= total - 1 - しきい値`）に、総数 0 の条件を足した。
 * iOS は末尾の 1 件が現れたとき（ProfileView.swift の loadMorePostsIfLast）に読むが、Android は手前から先読みする。
 */
internal fun isNearEnd(lastVisibleIndex: Int, totalItemsCount: Int, threshold: Int): Boolean =
    totalItemsCount > 0 && lastVisibleIndex >= totalItemsCount - 1 - threshold

/** 続きを読むか。失敗の後は読まない（再試行のボタンを押したときだけ読む。FeedScreen と同じ決まり）。 */
internal fun shouldLoadMore(nearEnd: Boolean, hasError: Boolean): Boolean = nearEnd && !hasError

/** ハッシュタグの 1 行。# を外して保存されているので、表示で付ける（投稿詳細と同じ）。無い・空なら null。 */
internal fun hashtagLine(hashtags: List<String>?): String? =
    hashtags?.takeIf { it.isNotEmpty() }?.joinToString(" ") { "#$it" }

/**
 * 件数が増えた・読み込みが終わったときにも判定し直す（末尾が見えたままでも続きを読む。FeedScreen と同じ）。
 * 失敗の後は自動で読み直さない。
 */
@Composable
private fun LoadMoreEffect(nearEnd: Boolean, state: FeedUiState, onLoadMore: () -> Unit) {
    LaunchedEffect(nearEnd, state.posts.size, state.isLoadingMore, state.isRefreshing) {
        if (shouldLoadMore(nearEnd, hasError = state.error != null)) onLoadMore()
    }
}

/**
 * 投稿の格子。末尾付近が見えたら [onLoadMore] を呼ぶ。末尾には [footer]（続きの読み込み中・失敗と再試行）を出す。
 * 末尾の表示はガラスのボタンを使うので、ガラスの画面のファイル（ProfileScreen.kt）から渡してもらう。
 *
 * @param header 一覧の先頭の項目として、投稿と一緒に送る見出し（横向き・大きな文字で、見出しが画面をふさがないように）。左右の余白は自分で持つ。
 */
@Composable
internal fun ProfilePostGrid(
    state: FeedUiState,
    onLoadMore: () -> Unit,
    onOpenPost: (PostId) -> Unit,
    header: @Composable () -> Unit,
    footer: @Composable () -> Unit,
) {
    val gridState = rememberLazyGridState()
    val nearEnd by remember {
        derivedStateOf {
            val last = gridState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: -1
            isNearEnd(last, gridState.layoutInfo.totalItemsCount, GRID_LOAD_MORE_THRESHOLD)
        }
    }
    LoadMoreEffect(nearEnd, state, onLoadMore)
    LazyVerticalGrid(columns = GridCells.Fixed(PROFILE_GRID_COLUMNS), state = gridState, modifier = Modifier.fillMaxSize()) {
        // 見出しは 3 列ぶんの幅で出す
        item(key = "header", span = { GridItemSpan(maxLineSpan) }) { header() }
        items(state.posts, key = { it.postId.value }) { post -> PostTile(post, onClick = { onOpenPost(post.postId) }) }
        item(key = "footer", span = { GridItemSpan(maxLineSpan) }) { footer() }
    }
}

/**
 * 投稿のリスト（1 件ずつ大きく出す）。続きの読み込み・末尾の表示は格子と同じ。
 *
 * @param likeCountOf 投稿に出すいいね数（押した結果の数があればそれ）。
 * @param cardModifier カードの面の修飾子。ガラスの面は ProfileScreen.kt（ガラスの画面）が渡す。
 * @param header 先頭の見出し（格子と同じもの）。
 * @param footer 末尾の表示（格子と同じもの）。
 */
@Composable
internal fun ProfilePostList(
    state: FeedUiState,
    onLoadMore: () -> Unit,
    onOpenPost: (PostId) -> Unit,
    likeCountOf: (PostView) -> Long,
    cardModifier: Modifier,
    header: @Composable () -> Unit,
    footer: @Composable () -> Unit,
) {
    val listState = rememberLazyListState()
    val nearEnd by remember {
        derivedStateOf {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: -1
            isNearEnd(last, listState.layoutInfo.totalItemsCount, LIST_LOAD_MORE_THRESHOLD)
        }
    }
    LoadMoreEffect(nearEnd, state, onLoadMore)
    // 余白の付け方はフィードの一覧と同じ（上の余白とカードの間は、一覧の設定でなく各カードの外側の上に付ける。
    // 一覧の設定に入れると、TalkBack が 1 ページ送った後に通り過ぎたカードが残る：FeedScreen の注記）
    // 左右の余白も各カードに付ける。見出しは自分の余白を持つので、一覧の設定に入れると見出しだけ二重に内側へ寄る
    LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
        item(key = "header") { header() }
        itemsIndexed(state.posts, key = { _, post -> post.postId.value }) { index, post ->
            ProfilePostCard(
                post = post,
                likeCount = likeCountOf(post),
                onClick = { onOpenPost(post.postId) },
                modifier = Modifier
                    .padding(horizontal = DesignTokens.Spacing.screenMargin)
                    .padding(top = if (index == 0) DesignTokens.Spacing.sm else DesignTokens.Spacing.lg)
                    .then(cardModifier),
            )
        }
        item(key = "footer") { footer() }
    }
}

/** 投稿 1 件の正方形のサムネイル。押すと投稿詳細を開く。 */
@Composable
private fun PostTile(post: PostView, onClick: () -> Unit) {
    val description = stringResource(R.string.profile_open_post)
    AsyncImage(
        model = post.coverImage.listUrl,
        // 画像だけのボタンなので、TalkBack には「投稿を開く」と読ませる
        contentDescription = description,
        contentScale = ContentScale.Crop,
        modifier = Modifier
            .padding(1.dp)
            .aspectRatio(1f)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .clickable(onClick = onClick),
    )
}

/**
 * リストの 1 件。iOS の PostCard（HomeView.swift）のうち、投稿の読み取りモデル（PostView）にあるものだけを出す：
 * 先頭の画像・複数枚の表示・キャプション（3 行まで）・ハッシュタグ・空の種類と時間帯・いいね数。
 * いいねの操作は付けない（数を文字で出すだけ）。投稿者の行・位置・曲つきの印は出さない。
 *
 * カード全体を押すと投稿詳細を開く。TalkBack には「投稿を開く」を押したときの動作として伝え、中身（キャプションなど）は続けて読ませる。
 */
@Composable
private fun ProfilePostCard(post: PostView, likeCount: Long, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clickable(onClickLabel = stringResource(R.string.profile_open_post), onClick = onClick)
            .padding(DesignTokens.Spacing.cardPadding),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        Box {
            // 写真は飾りではなく投稿の中身だが、読み上げる文は無いので説明は付けない（カードの押下の説明は上の onClickLabel）
            AsyncImage(
                model = post.coverImage.listUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
                    .clip(RoundedCornerShape(12.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            // 複数枚の表示（フィードのカードと同じ札。文字なので TalkBack はそのまま「3枚」と読む）
            if (post.hasMultipleImages) {
                val badge = LocalSkyPalette.current.photoBadge
                Surface(
                    shape = RoundedCornerShape(DesignTokens.Radius.sm),
                    color = badge.scrim,
                    contentColor = badge.text,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(DesignTokens.Spacing.sm),
                ) {
                    Text(
                        text = stringResource(R.string.feed_image_count, post.images.size),
                        modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm, vertical = DesignTokens.Spacing.xs),
                    )
                }
            }
        }
        // iOS：lineLimit(3)
        post.caption?.takeIf { it.isNotBlank() }?.let {
            Text(text = it, style = MaterialTheme.typography.bodyLarge, maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
        hashtagLine(post.hashtags)?.let { Text(text = it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary) }
        // 空の種類・時間帯（iOS と同じ表示名）。文字を大きくしたら折り返す
        FlowRow(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            post.skyType?.let { Text(text = it.displayName, style = MaterialTheme.typography.bodySmall) }
            post.timeOfDay?.let { Text(text = it.displayName, style = MaterialTheme.typography.bodySmall) }
        }
        // いいね数は文字だけ。操作は足さない
        Text(
            text = stringResource(R.string.feed_likes_count, likeCount),
            style = MaterialTheme.typography.bodyMedium,
        )
    }
}
