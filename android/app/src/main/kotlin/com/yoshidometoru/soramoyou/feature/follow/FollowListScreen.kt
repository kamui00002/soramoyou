// ⭐️ フォロワー一覧・フォロー中一覧の画面：行・フォローと削除のボタン・状態ごとの表示・削除の確認（Android のフォロー。要件 3・4・5・9.1・9.3・9.6〜9.9。iOS: Views/FollowListView.swift）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.FollowRow
import com.yoshidometoru.soramoyou.data.model.PublicProfileView
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first

/** 末尾からこの件数以内の行が見えたら、続きを読む（フィードと同じ）。 */
private const val LOAD_MORE_THRESHOLD = 3

/** 名前に残す最小の幅の文字数。これより狭くなるときは、ボタンを次の行へ回す（BlockListScreen と同じ）。 */
private const val NAME_MIN_CHARS = 4

/** 一覧の題と 0 件の文。 */
internal data class FollowListTexts(@param:StringRes val title: Int, @param:StringRes val emptyTitle: Int, @param:StringRes val emptyMessage: Int)

internal fun followListTextsOf(kind: FollowListKind): FollowListTexts = when (kind) {
    FollowListKind.FOLLOWERS ->
        FollowListTexts(R.string.follow_followers, R.string.follow_empty_followers_title, R.string.follow_empty_followers_message)
    FollowListKind.FOLLOWING ->
        FollowListTexts(R.string.follow_following, R.string.follow_empty_following_title, R.string.follow_empty_following_message)
}

/** 行に出す名前。公開プロフィールが読めていない・無い・名前が無い人は「ユーザー」。 */
internal fun followRowNameOf(profile: PublicProfileView?): String = profile?.author?.name ?: AuthorDisplay.FALLBACK_NAME

/** 削除の確認の見出しに入れる名前。名前が読めていなければ null（画面は「このユーザー」を入れる）。 */
internal fun removalNameOf(profile: PublicProfileView?): String? = profile?.author?.name?.takeIf { it != AuthorDisplay.FALLBACK_NAME }

/** 削除の確認と読み上げに出す名前。名前が読めていなければ「このユーザー」。 */
@Composable
private fun removalDisplayNameOf(profile: PublicProfileView?): String =
    removalNameOf(profile) ?: stringResource(R.string.follow_remove_confirm_name_fallback)

/** フォローの状態を読めなかった案内と再試行を出すか。行が自分だけのときのように、フォローのボタンが 1 つも無い一覧では出さない。 */
internal fun showsFollowLoadFailed(failed: Boolean, states: Collection<FollowButtonState>): Boolean =
    failed && states.any { it != FollowButtonState.Hidden }

/**
 * オフラインのとき、フォローの操作ができない理由を出すか。押せなくなるボタンが 1 つも無い画面（書き込みが無効なビルドなど）では出さない。
 *
 * @param states 表示している行のボタンの状態。
 */
internal fun hasFollowControls(states: Collection<FollowButtonState>, canRemove: Boolean): Boolean =
    states.isNotEmpty() && (canRemove || states.any { it != FollowButtonState.Hidden })

/** 末尾に読み込み中の印を出すか。0 行のまま続きを読む間（先頭のページの全員を除いたときなど）は、読み始める前から出しておく。 */
internal fun showsLoadingFooter(state: FollowListUiState): Boolean =
    state.isLoadingMore || (state.rows.isEmpty() && state.error == null && !state.reachedEnd)

/**
 * フォロワー一覧・フォロー中一覧の画面。上に戻る・題・案内、その下に [followListContentOf] で決めた表示を出す。
 * 画面名と開いたことの計測は、行き先の側が戻る履歴の 1 枚ごとに 1 回送る（ここでは送らない）。
 *
 * @param self いまログインしている人。自分の行は、押しても移らない。
 * @param onOpenProfile 行の人のプロフィールを開く。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FollowListScreen(
    viewModel: FollowListViewModel,
    self: Uid?,
    onBack: () -> Unit,
    onOpenProfile: (Uid) -> Unit,
    modifier: Modifier = Modifier,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val follows by viewModel.follows.collectAsStateWithLifecycle()
    val followLoadFailed by viewModel.followLoadFailed.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    val texts = followListTextsOf(viewModel.kind)
    val content = followListContentOf(state)
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(texts.title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier
                .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm)
                .semantics { heading() },
        )
        RemovedAnnouncement(
            followId = state.removed?.followId,
            name = state.removed?.let { removalDisplayNameOf(state.profiles[it.uid]) }.orEmpty(),
            alreadyAnnounced = state.removedAnnounced,
            onAnnounced = viewModel::onRemovedAnnounced,
        )
        // 案内は行があるときだけ出す（無いときは、下の状態の表示が理由と再試行を持つ）
        if (state.rows.isNotEmpty()) {
            val noticeModifier = Modifier.padding(horizontal = DesignTokens.Spacing.lg)
            if (showsFollowLoadFailed(followLoadFailed, follows.values)) FollowLoadFailedNotice(isOnline, viewModel::retryOwnFollowing, noticeModifier)
            if (hasFollowControls(follows.values, viewModel.canRemove)) FollowOfflineNotice(isOnline, noticeModifier)
        }
        // 引っ張って更新の表示は、行があるときの読み直しだけに出す（行が無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = state.isRefreshing && state.rows.isNotEmpty(),
            onRefresh = viewModel::refresh,
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) {
            when (content) {
                FeedContent.LOADING -> LoadingContent()
                FeedContent.ERROR ->
                    ErrorContent(onRetry = viewModel::refresh, message = stringResource(feedErrorMessageRes(requireNotNull(state.error))))
                FeedContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = viewModel::refresh)
                FeedContent.EMPTY -> EmptyContent(message = "${stringResource(texts.emptyTitle)}\n${stringResource(texts.emptyMessage)}")
                FeedContent.LIST -> FollowRows(state, onLoadMore = viewModel::loadMore) { row ->
                    FollowRowItem(
                        profile = state.profiles[row.uid],
                        follow = follows[row.uid] ?: FollowButtonState.Checking,
                        isOnline = isOnline,
                        isOwnFollowersList = viewModel.isOwnFollowersList,
                        isRemoving = state.isRemoving,
                        onOpen = if (row.uid == self) null else ({ onOpenProfile(row.uid) }),
                        onSetFollowing = { viewModel.setFollowing(row.uid, it) },
                        onRemove = if (viewModel.canRemove) ({ viewModel.requestRemove(row) }) else null,
                    )
                }
            }
        }
    }
    state.removalCandidate?.let { row ->
        RemoveFollowerDialog(
            name = removalDisplayNameOf(state.profiles[row.uid]),
            onConfirm = viewModel::confirmRemove,
            onCancel = viewModel::cancelRemove,
        )
    }
    FollowFailureDialog(state.notice, onDismiss = viewModel::dismissNotice)
}

/**
 * フォロワーの削除に成功したことの読み上げ。目に見える表示は無い（行が消えることで分かる）。
 * 行と一緒に「削除」のボタンも消えて読み上げの位置が画面の先頭へ移るので、消えたことを文で伝える。
 * 文が変わったときに読まれるように、部品は [followId] が null の間も置いておく。その間は説明文を付けない（空の文を付けると、
 * 何も読まない止まり所になる。2026-12-26 に AVD の TalkBack で確認）。大きさ 0 の部品は読まれないので 1dp にする。
 *
 * 文は、確認の窓が閉じてこの画面に戻り、[REMOVED_ANNOUNCEMENT_DELAY_MS] 待ってから出す。窓が閉じるのと同時に出すと、
 * 変化の知らせが TalkBack に届かないことがある（同じ日に、削除 5 回のうち 1 回で確認）。
 *
 * 1 回の削除につき 1 回だけ読む。文を出したら [onAnnounced] で伝え、行のプロフィールから戻ったときや回転の後（[alreadyAnnounced]）は出さない。
 * 名前は文を出す時に決める。後から名前が届いても読み直さない。
 *
 * @param followId 削除したフォローの ID。null なら読むものが無い。
 */
@Composable
private fun RemovedAnnouncement(followId: String?, name: String, alreadyAnnounced: Boolean, onAnnounced: () -> Unit) {
    val windowInfo = LocalWindowInfo.current
    val currentName by rememberUpdatedState(name)
    var announced by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(followId, windowInfo) {
        announced = null
        if (followId == null || alreadyAnnounced) return@LaunchedEffect
        snapshotFlow { windowInfo.isWindowFocused }.first { it }
        delay(REMOVED_ANNOUNCEMENT_DELAY_MS)
        announced = currentName
        onAnnounced()
    }
    val message = announced?.let { stringResource(R.string.follower_removed_a11y, it) }
    Box(
        Modifier.size(1.dp).semantics {
            liveRegion = LiveRegionMode.Polite
            if (message != null) contentDescription = message
        },
    )
}

/** フォロワーの削除を読み上げるまでに、画面へ戻ってから待つ時間。 */
private const val REMOVED_ANNOUNCEMENT_DELAY_MS = 500L

/** 行の並び。末尾付近が見えたら [onLoadMore] を呼ぶ。0 行でも末尾は出し、続きを読む。 */
@Composable
private fun FollowRows(state: FollowListUiState, onLoadMore: () -> Unit, row: @Composable (FollowRow) -> Unit) {
    val listState = rememberLazyListState()
    val nearEnd by remember {
        derivedStateOf {
            // 項目がまだ 1 つも配置されていない間（作った直後・戻った直後）は、末尾が見えたことにしない
            val info = listState.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            info.totalItemsCount > 0 && last >= info.totalItemsCount - 1 - LOAD_MORE_THRESHOLD
        }
    }
    // 起点（next）も見るのは、除いて 0 行のままのページが続いたときにも、続きを読むため。失敗の後は自動で読み直さない
    LaunchedEffect(nearEnd, state.rows.size, state.next, state.isLoadingMore, state.isRefreshing) {
        if (nearEnd && state.error == null) onLoadMore()
    }
    LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
        items(state.rows, key = { "row:${it.followId}" }) { row(it) }
        item(key = "footer") { FollowListFooter(state, onRetry = onLoadMore) }
    }
}

/**
 * 1 人分の行。アイコン・名前・自己紹介の塊と、フォロー・削除のボタン。
 * 名前に [NAME_MIN_CHARS] 文字ぶんの幅も残せないとき（文字 200% など）は、ボタンが次の行へ回る（BlockListScreen の行と同じ形）。
 *
 * @param onOpen プロフィールを開く。null なら塊を押せない（自分の行）。
 * @param onRemove 「削除」を押した。null なら「削除」を出さない。
 */
@Composable
private fun FollowRowItem(
    profile: PublicProfileView?,
    follow: FollowButtonState,
    isOnline: Boolean,
    isOwnFollowersList: Boolean,
    isRemoving: Boolean,
    onOpen: (() -> Unit)?,
    onSetFollowing: (Boolean) -> Unit,
    onRemove: (() -> Unit)?,
) {
    val name = followRowNameOf(profile)
    val nameMinWidth = with(LocalDensity.current) { (MaterialTheme.typography.titleMedium.fontSize * NAME_MIN_CHARS).toDp() }
    FlowRow(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            // clickable は中の文字（名前と自己紹介）を 1 つにまとめて読ませる
            modifier = Modifier
                .weight(1f)
                .then(if (onOpen != null) Modifier.clickable(role = Role.Button, onClick = onOpen) else Modifier)
                .heightIn(min = 48.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            // アイコンは名前の横に出す飾りなので、TalkBack には読ませない（名前を読む）
            AsyncImage(
                model = profile?.author?.photoUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            Column(modifier = Modifier.widthIn(min = nameMinWidth)) {
                Text(text = name, style = MaterialTheme.typography.titleMedium)
                profile?.bio?.takeIf { it.isNotBlank() }?.let { Text(text = it, style = MaterialTheme.typography.bodySmall) }
            }
        }
        FollowButton(
            state = follow,
            kind = FollowTargetKind.USER,
            name = name,
            isOnline = isOnline,
            onSetFollowing = onSetFollowing,
            isOwnFollowersList = isOwnFollowersList,
            announceLoading = false,
        )
        onRemove?.let {
            val description = stringResource(R.string.follow_a11y_remove, name)
            OutlinedButton(onClick = it, enabled = isOnline && !isRemoving, modifier = Modifier.semantics { contentDescription = description }) {
                // だれを外すかまで読ませるので、中の「削除」は読ませない
                Text(stringResource(R.string.action_delete), modifier = Modifier.clearAndSetSemantics {})
            }
        }
    }
}

/** 一覧の末尾。読み込み中の印と、続きの失敗の文と再試行。 */
@Composable
private fun FollowListFooter(state: FollowListUiState, onRetry: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        val error = state.error
        when {
            showsLoadingFooter(state) -> {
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

/** フォロワーの削除の確認。外を押す・戻る操作はキャンセルと同じ。 */
@Composable
private fun RemoveFollowerDialog(name: String, onConfirm: () -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text(stringResource(R.string.follow_remove_confirm_title, name)) },
        text = { Text(stringResource(R.string.follow_remove_confirm_message)) },
        // 2 つのボタンは自分で縦に並べて渡す（LeaveDialog と同じ）。confirmButton と dismissButton に分けると、文字 200% で
        // 「フォロワーから削除」が 2 行に折れたとき、「キャンセル」と押せる範囲が重なる（2026-12-26 に AVD で確認）。
        confirmButton = {
            Column(modifier = Modifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
                TextButton(onClick = onConfirm) {
                    Text(stringResource(R.string.follow_remove_follower_action), color = MaterialTheme.colorScheme.error)
                }
                TextButton(onClick = onCancel) { Text(stringResource(R.string.action_cancel)) }
            }
        },
    )
}
