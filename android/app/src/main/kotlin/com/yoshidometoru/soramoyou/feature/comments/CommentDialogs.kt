// ⭐️ コメントのダイアログ：削除の確認・削除の失敗・ブロック（android-comments 要件 4.3・4.9・6.8・6.12・8.1）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.moderation.ModerationDialogs

/** コメント欄のダイアログの全部。画面に 1 つだけ置く。 */
@Composable
internal fun CommentDialogs(viewModel: CommentsViewModel) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    val moderation by viewModel.moderation.state.collectAsStateWithLifecycle()
    if (state.confirmingDelete != null) DeleteConfirmDialog(isOnline, onConfirm = viewModel::confirmDelete, onCancel = viewModel::cancelDelete)
    state.deleteError?.let { error ->
        AlertDialog(
            onDismissRequest = viewModel::dismissDeleteFailure,
            title = { Text(stringResource(R.string.detail_delete_failed_title)) },
            text = { Text(stringResource(feedErrorMessageRes(error))) },
            confirmButton = { TextButton(onClick = viewModel::dismissDeleteFailure) { Text(stringResource(R.string.action_ok)) } },
        )
    }
    ModerationDialogs(moderation, viewModel.moderation.handlers)
}

/** 削除の確認。出している間に通信が切れたら、「削除」を押せなくして理由を出す。 */
@Composable
private fun DeleteConfirmDialog(isOnline: Boolean, onConfirm: () -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text(stringResource(R.string.comment_delete_confirm_title)) },
        text = if (isOnline) null else ({ Text(stringResource(R.string.comment_offline)) }),
        confirmButton = {
            TextButton(onClick = onConfirm, enabled = isOnline) {
                // 押せない間は、部品の薄い色に任せる
                if (isOnline) {
                    Text(stringResource(R.string.action_delete), color = MaterialTheme.colorScheme.error)
                } else {
                    Text(stringResource(R.string.action_delete))
                }
            }
        },
        dismissButton = { TextButton(onClick = onCancel) { Text(stringResource(R.string.action_cancel)) } },
    )
}
