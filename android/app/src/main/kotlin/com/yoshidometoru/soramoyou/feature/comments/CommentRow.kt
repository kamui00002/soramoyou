// ⭐️ コメントの行と「…」のメニュー（android-comments 要件 1.3・1.6・1.7・1.10・1.11・4.1・4.2・6.7・8.5・8.9・8.10）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.repository.CommentView
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import java.time.Instant
import java.time.ZoneId

/**
 * コメント 1 件。
 *
 * @param onOpenAuthor プロフィールを開く。null なら名前と写真を押せない（自分の行など）。
 * @param menu 行の右に置く「…」。
 */
@Composable
internal fun CommentRow(comment: CommentView, author: CommentAuthor, onOpenAuthor: (() -> Unit)?, menu: @Composable () -> Unit) {
    // 描いたときの時刻で決め、時計に合わせて動かさない（iOS と同じ）
    val time = remember(comment.createdAt) { comment.createdAt?.let { commentTimeText(it, Instant.now(), ZoneId.systemDefault()) } }
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(modifier = Modifier.weight(1f)) {
            Row(
                modifier = Modifier
                    .then(if (onOpenAuthor != null) Modifier.clickable(role = Role.Button, onClick = onOpenAuthor) else Modifier)
                    .heightIn(min = 48.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
            ) {
                // 写真は名前の横の飾りなので、TalkBack には読ませない
                AsyncImage(
                    model = author.photoUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                )
                Text(text = author.name, style = MaterialTheme.typography.titleSmall)
            }
            Text(text = comment.content, style = MaterialTheme.typography.bodyMedium)
            time?.let { Text(text = it, style = MaterialTheme.typography.bodySmall) }
        }
        menu()
    }
}

/**
 * 行の「…」。[actions] が空なら何も出さない。形は投稿の「…」（ModerationMenuButton）と同じ。
 *
 * @param authorName 行に出している名前。TalkBack に、だれのコメントのメニューかを読ませる。
 * @param isDeleting この行の削除の通信中か。「…」を押せなくする。
 * @param isBlocking ブロックの送信中か。
 */
@Composable
internal fun CommentMenuButton(
    authorName: String,
    actions: List<CommentAction>,
    isOnline: Boolean,
    isDeleting: Boolean,
    isBlocking: Boolean,
    onSelect: (CommentAction) -> Unit,
) {
    if (actions.isEmpty()) return
    var expanded by remember { mutableStateOf(false) }
    val description = stringResource(R.string.comment_menu_a11y, authorName)
    Box {
        TextButton(
            onClick = { expanded = true },
            enabled = !isDeleting,
            modifier = Modifier.semantics { contentDescription = description },
        ) {
            Text(stringResource(R.string.action_more), modifier = Modifier.clearAndSetSemantics {})
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            actions.forEach { action ->
                DropdownMenuItem(
                    text = {
                        Text(
                            stringResource(
                                when (action) {
                                    CommentAction.DELETE -> R.string.action_delete
                                    CommentAction.BLOCK -> R.string.action_block_user
                                },
                            ),
                        )
                    },
                    onClick = {
                        expanded = false
                        onSelect(action)
                    },
                    enabled = areCommentActionsEnabled(isOnline, isBlocking),
                    colors = MenuDefaults.itemColors(textColor = MaterialTheme.colorScheme.error),
                )
            }
            if (!isOnline) {
                Text(
                    text = stringResource(R.string.comment_offline),
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.padding(horizontal = DesignTokens.Spacing.md, vertical = DesignTokens.Spacing.sm),
                )
            }
        }
    }
}
