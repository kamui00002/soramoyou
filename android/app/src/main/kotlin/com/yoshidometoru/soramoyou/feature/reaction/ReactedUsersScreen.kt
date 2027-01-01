// ⭐️ 「反応してくれた人」の画面：説明・行・フォローのボタン・状態ごとの表示（android-reacted-users。iOS: Views/ReactedUsersView.swift）
package com.yoshidometoru.soramoyou.feature.reaction

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.follow.FollowButton
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowFailureDialog
import com.yoshidometoru.soramoyou.feature.follow.FollowLoadFailedNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowOfflineNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowTargetKind
import com.yoshidometoru.soramoyou.feature.follow.hasFollowControls
import com.yoshidometoru.soramoyou.feature.follow.showsFollowLoadFailed
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/** 名前に残す最小の幅の文字数。これより狭くなるときは、ボタンを次の行へ回す（フォローの一覧と同じ）。 */
private const val NAME_MIN_CHARS = 4

/**
 * 「反応してくれた人」の画面。上に戻ると題、その下に [reactedUsersContentOf] で決めた表示を出す。
 *
 * @param onOpenProfile 行の人のプロフィールを開く。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReactedUsersScreen(
    viewModel: ReactedUsersViewModel,
    onBack: () -> Unit,
    onOpenProfile: (Uid) -> Unit,
    modifier: Modifier = Modifier,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val follows by viewModel.follows.collectAsStateWithLifecycle()
    val followLoadFailed by viewModel.followLoadFailed.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(R.string.reacted_users_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier
                .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm)
                .semantics { heading() },
        )
        // 引っ張って更新の表示は、行があるときの読み直しだけに出す（行が無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = state.isRefreshing && state.users.isNotEmpty(),
            onRefresh = viewModel::refresh,
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) {
            when (reactedUsersContentOf(state)) {
                FeedContent.LOADING -> LoadingContent()
                FeedContent.ERROR ->
                    ErrorContent(onRetry = viewModel::refresh, message = stringResource(feedErrorMessageRes(requireNotNull(state.error))))
                FeedContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = viewModel::refresh)
                FeedContent.EMPTY -> EmptyContent(
                    message = stringResource(R.string.reacted_users_empty_title),
                    description = stringResource(R.string.reacted_users_empty_message),
                )
                FeedContent.LIST -> LazyColumn(modifier = Modifier.fillMaxSize()) {
                    // 案内は行があるときだけ出す（無いときは、ほかの表示が理由と再試行を持つ）。一覧と一緒に送る：
                    // 上に固定すると、文字 200%・横向きで案内が 2 つ出たときに、一覧が 1 行も見えなくなる（2027-01-01 に AVD で確認）。
                    // 別の項目にすると、後から出た案内が送り位置の上に隠れるので、いつもある説明の文と同じ項目に入れる
                    item(key = "intro") {
                        Column(modifier = Modifier.padding(horizontal = DesignTokens.Spacing.lg)) {
                            if (showsFollowLoadFailed(followLoadFailed, follows.values)) FollowLoadFailedNotice(isOnline, viewModel::retryOwnFollowing)
                            if (hasFollowControls(follows.values, canRemove = false)) FollowOfflineNotice(isOnline)
                            Text(
                                text = stringResource(R.string.reacted_users_intro),
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.padding(vertical = DesignTokens.Spacing.sm),
                            )
                        }
                    }
                    items(state.users, key = { "user:${it.uid.value}" }) { user ->
                        ReactedUserRow(
                            author = authors[user.uid],
                            reactionCount = user.reactionCount,
                            follow = follows[user.uid] ?: FollowButtonState.Checking,
                            isOnline = isOnline,
                            onOpen = { onOpenProfile(user.uid) },
                            onSetFollowing = { viewModel.setFollowing(user.uid, it) },
                        )
                    }
                }
            }
        }
    }
    FollowFailureDialog(state.notice, onDismiss = viewModel::dismissNotice)
}

/**
 * 1 人分の行。アイコン・名前・いいねの件数の塊と、フォローのボタン。
 * 名前に [NAME_MIN_CHARS] 文字ぶんの幅も残せないとき（文字 200% など）は、ボタンが次の行へ回る（フォローの一覧の行と同じ形）。
 *
 * @param author 名前とアイコン。まだ読めていなければ null（「ユーザー」と出す）。
 */
@Composable
private fun ReactedUserRow(
    author: AuthorDisplay?,
    reactionCount: Int,
    follow: FollowButtonState,
    isOnline: Boolean,
    onOpen: () -> Unit,
    onSetFollowing: (Boolean) -> Unit,
) {
    val name = author?.name ?: AuthorDisplay.FALLBACK_NAME
    val nameMinWidth = with(LocalDensity.current) { (MaterialTheme.typography.titleMedium.fontSize * NAME_MIN_CHARS).toDp() }
    FlowRow(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            // clickable は中の文字（名前と件数）を 1 つにまとめて読ませる。説明文を付けると件数が読まれなくなるので、
            // 「〜のプロフィールを開く」は押したときの動きの説明として渡す
            modifier = Modifier
                .weight(1f)
                .clickable(onClickLabel = stringResource(R.string.reacted_users_row_a11y, name), role = Role.Button, onClick = onOpen)
                .heightIn(min = 48.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            // アイコンは名前の横に出す飾りなので、TalkBack には読ませない（名前を読む）
            AsyncImage(
                model = author?.photoUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            Column(modifier = Modifier.widthIn(min = nameMinWidth)) {
                Text(text = name, style = MaterialTheme.typography.titleMedium)
                Text(text = stringResource(R.string.reacted_users_count, reactionCount), style = MaterialTheme.typography.bodySmall)
            }
        }
        FollowButton(
            state = follow,
            kind = FollowTargetKind.USER,
            name = name,
            isOnline = isOnline,
            onSetFollowing = onSetFollowing,
            announceLoading = false,
        )
    }
}
