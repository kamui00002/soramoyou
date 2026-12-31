// ⭐️ コメント欄：件数・見出し・一覧（android-comments 要件 1・5・6.4・6.6・8）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.CommentView
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.moderation.ModerationSendingNotice
import com.yoshidometoru.soramoyou.ui.component.offlineRetryState
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first

/** いいねの横に出す件数。絵と数字は、TalkBack には「コメント 3件」とまとめて読ませる。 */
@Composable
internal fun CommentCountLabel(count: Long) {
    val description = stringResource(R.string.comment_count_a11y, count)
    Row(
        modifier = Modifier.clearAndSetSemantics { contentDescription = description },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs),
    ) {
        Icon(imageVector = CommentIcon, contentDescription = null, modifier = Modifier.size(20.dp))
        Text(text = count.toString(), style = MaterialTheme.typography.bodyMedium)
    }
}

/**
 * 投稿のカードの下に置くコメント欄。縦に送る面の中に置かれるので、中では縦に送らない。
 *
 * @param surface 欄の面。根に付ける。
 */
@Composable
internal fun CommentSection(viewModel: CommentsViewModel, onOpenAuthor: (Uid) -> Unit, surface: Modifier) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val moderation by viewModel.moderation.state.collectAsStateWithLifecycle()
    Column(
        modifier = surface.padding(DesignTokens.Spacing.cardPadding),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
    ) {
        Box {
            CommentHeader(state.count.shown)
            DeletedAnnouncement(state.deletedToAnnounce, onAnnounced = viewModel::onDeletionAnnounced)
        }
        CommentInput(
            input = state.input,
            isOnline = isOnline,
            acceptsComments = state.acceptsComments,
            onDraftChange = viewModel::onDraftChange,
            onSend = viewModel::send,
        )
        ModerationSendingNotice(moderation)
        CommentList(state.list, isOnline, invitesComment = state.acceptsComments, onLoadMore = viewModel::loadMore, onRetry = viewModel::retry) { comment ->
            val author = commentAuthorOf(comment, authors[comment.userId])
            CommentRow(
                comment = comment,
                author = author,
                onOpenAuthor = if (canOpenCommentAuthor(comment.userId, viewModel.viewer)) ({ onOpenAuthor(comment.userId) }) else null,
            ) {
                CommentMenuButton(
                    authorName = author.name,
                    actions = viewModel.actionsFor(comment),
                    isOnline = isOnline,
                    isDeleting = comment.id in state.deletingIds,
                    isBlocking = moderation.sending,
                    onSelect = { action ->
                        when (action) {
                            CommentAction.DELETE -> viewModel.requestDelete(comment)
                            CommentAction.BLOCK -> viewModel.requestBlock(comment)
                        }
                    },
                )
            }
        }
    }
}

/** 見出し。0 件なら「コメント」だけにする。 */
@Composable
private fun CommentHeader(count: Long) {
    val title = stringResource(R.string.comment_title)
    val description = if (count > 0) stringResource(R.string.comment_count_a11y, count) else title
    Row(
        modifier = Modifier.clearAndSetSemantics {
            heading()
            contentDescription = description
        },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        Text(text = title, style = MaterialTheme.typography.titleMedium)
        if (count > 0) Text(text = count.toString(), style = MaterialTheme.typography.titleMedium)
    }
}

/**
 * 行の並びと、行が無いときの文と、行の下。StateContents.kt の表示は縦に送る面の中に置けないので、同じ文言の小さな部品で出す。
 *
 * @param invitesComment 1 件も無いときに「最初のコメントを投稿しよう」も出すか。コメントできない投稿では出さない。
 */
@Composable
private fun CommentList(
    list: CommentListState,
    isOnline: Boolean,
    invitesComment: Boolean,
    onLoadMore: () -> Unit,
    onRetry: () -> Unit,
    row: @Composable (CommentView) -> Unit,
) {
    val content = commentContentOf(list)
    if (content.rows.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            content.rows.forEachIndexed { index, comment ->
                key(comment.id) {
                    if (index > 0) HorizontalDivider()
                    row(comment)
                }
            }
        }
    }
    when (content.message) {
        CommentMessage.EMPTY -> CenteredColumn {
            Text(stringResource(R.string.comment_empty_title), style = MaterialTheme.typography.bodyMedium)
            if (invitesComment) Text(stringResource(R.string.comment_empty_message), style = MaterialTheme.typography.bodySmall)
        }
        CommentMessage.NONE_VISIBLE -> CenteredColumn {
            Text(stringResource(R.string.comment_none_visible), style = MaterialTheme.typography.bodyMedium)
        }
        null -> Unit
    }
    when (content.footer) {
        CommentFooter.NONE -> Unit
        CommentFooter.LOADING -> CenteredColumn {
            CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp)
            Text(stringResource(R.string.comment_loading), style = MaterialTheme.typography.bodySmall)
        }
        // 押した後も同じ部品を残す（別の部品に替えると、TalkBack の位置が失われる）
        CommentFooter.LOAD_MORE, CommentFooter.LOADING_MORE -> CenteredColumn {
            val loading = content.footer == CommentFooter.LOADING_MORE
            OutlinedButton(onClick = onLoadMore, enabled = !loading) {
                if (loading) {
                    CircularProgressIndicator(
                        modifier = Modifier
                            .padding(end = DesignTokens.Spacing.sm)
                            .size(20.dp),
                        color = LocalContentColor.current,
                        strokeWidth = 2.dp,
                    )
                }
                Text(stringResource(R.string.comment_load_more))
            }
        }
        CommentFooter.FAILED -> LoadFailure(list, isOnline, onRetry)
    }
}

/** 読み込みの失敗の理由と再試行。オフラインで失敗したときは、接続が戻るまで再試行を押せない。 */
@Composable
private fun LoadFailure(list: CommentListState, isOnline: Boolean, onRetry: () -> Unit) {
    val error = list.error ?: return
    val offline = if (list.failedWhileOffline) offlineRetryState(isOnline) else null
    CenteredColumn {
        Column(
            modifier = Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(stringResource(offline?.titleRes ?: feedErrorMessageRes(error)), style = MaterialTheme.typography.bodyMedium)
            offline?.let { Text(stringResource(it.messageRes), style = MaterialTheme.typography.bodySmall) }
        }
        Button(onClick = onRetry, enabled = offline?.retryEnabled ?: true) { Text(stringResource(R.string.action_retry)) }
    }
}

@Composable
private fun CenteredColumn(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        horizontalAlignment = Alignment.CenterHorizontally,
        content = content,
    )
}

/**
 * 削除に成功したことの読み上げ。目に見える表示は無い。部品の置き方と待つ時間の理由は、フォロワーの削除の読み上げ
 * （FollowListScreen.kt の RemovedAnnouncement）と同じ。
 *
 * @param commentId まだ読み上げていない、消したコメント。null なら読むものが無い。
 */
@Composable
private fun DeletedAnnouncement(commentId: String?, onAnnounced: () -> Unit) {
    val windowInfo = LocalWindowInfo.current
    val currentOnAnnounced by rememberUpdatedState(onAnnounced)
    var announced by remember { mutableStateOf(false) }
    LaunchedEffect(commentId, windowInfo) {
        // 読み上げた後に null に戻る。文はそのまま残し、次に消したときに付け直す
        if (commentId == null) return@LaunchedEffect
        announced = false
        snapshotFlow { windowInfo.isWindowFocused }.first { it }
        delay(DELETED_ANNOUNCEMENT_DELAY_MS)
        announced = true
        currentOnAnnounced()
    }
    val message = stringResource(R.string.comment_deleted_a11y)
    Box(
        Modifier.size(1.dp).semantics {
            liveRegion = LiveRegionMode.Polite
            if (announced) contentDescription = message
        },
    )
}

/** 削除を読み上げるまでに、画面へ戻ってから待つ時間。 */
private const val DELETED_ANNOUNCEMENT_DELAY_MS = 500L
