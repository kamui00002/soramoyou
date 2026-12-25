// ⭐️ フォローの操作の失敗とタグの上限を知らせるダイアログ（Android のフォロー。要件 1.11・1.12・3.13・4.8・5.8・6.7・6.13）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yoshidometoru.soramoyou.R

/** 失敗 [failure] を知らせる。null なら何も出さない。理由が無い失敗（フォローが断られたとき）は、見出しだけを出す。 */
@Composable
fun FollowFailureDialog(failure: FollowFailureText?, onDismiss: () -> Unit) {
    if (failure == null) return
    FollowNoticeDialog(title = stringResource(failure.title), message = failure.reason?.let { stringResource(it) }, onDismiss = onDismiss)
}

/** 見出し [title] と本文 [message] のうち、null でないものを出す。閉じるのは「OK」・外を押す・戻る操作。 */
@Composable
fun FollowNoticeDialog(title: String?, message: String?, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = title?.let { { Text(it) } },
        text = message?.let { { Text(it) } },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.action_ok)) } },
    )
}
