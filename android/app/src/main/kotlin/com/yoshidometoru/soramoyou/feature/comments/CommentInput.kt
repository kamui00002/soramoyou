// ⭐️ コメントの入力欄と、キーボードの上に見せる仕組み（android-comments 要件 2・3.7・3.9・3.15・8.1・8.2・8.4・8.7〜8.11）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.flow.collectLatest

/**
 * 入力欄・文字数・送信のボタンと、その下の案内。[acceptsComments] が false なら、入力欄の代わりに「コメントできません」を出す。
 */
@Composable
internal fun CommentInput(input: CommentInputState, isOnline: Boolean, acceptsComments: Boolean, onDraftChange: (String) -> Unit, onSend: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
        if (acceptsComments) {
            CommentEditor(input, canSend = canSendComment(input, isOnline, acceptsComments), onDraftChange, onSend)
            if (input.isTooLong) Notice(R.string.comment_too_long, MaterialTheme.colorScheme.error)
            input.error?.let { error ->
                Column(modifier = Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
                    Text(
                        text = stringResource(R.string.feedback_failed_title),
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.titleSmall,
                    )
                    Text(
                        text = stringResource(feedErrorMessageRes(error)),
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
            }
            if (input.sent) Notice(R.string.feedback_done_title)
        } else {
            Text(stringResource(R.string.comment_not_allowed), style = MaterialTheme.typography.bodyMedium)
        }
        if (!isOnline) Text(stringResource(R.string.comment_offline), style = MaterialTheme.typography.bodySmall)
    }
}

/** 出たときに TalkBack が 1 回読む文。 */
@Composable
private fun Notice(text: Int, color: Color = Color.Unspecified) {
    Text(
        text = stringResource(text),
        color = color,
        style = MaterialTheme.typography.bodySmall,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
}

/**
 * 入力欄と送信のボタン。入力中は、ボタンまでをキーボードの上に見せる。
 * 横向きや文字 200% で全部が入りきらない間は、欄の行数を減らす。1 行でも入らなければ、打っている所を優先する。
 */
@Composable
private fun CommentEditor(input: CommentInputState, canSend: Boolean, onDraftChange: (String) -> Unit, onSend: () -> Unit) {
    val requester = remember { BringIntoViewRequester() }
    val density = LocalDensity.current
    val ime = WindowInsets.ime
    var focused by remember { mutableStateOf(false) }
    var height by remember { mutableIntStateOf(0) }
    var maxLines by remember { mutableIntStateOf(INPUT_MAX_LINES) }
    // 座標は描画に使わないので、変わっても描き直さない入れ物に置く
    val placed = remember { arrayOfNulls<LayoutCoordinates>(1) }
    LaunchedEffect(focused, ime, density) {
        if (!focused) {
            maxLines = INPUT_MAX_LINES
            return@LaunchedEffect
        }
        snapshotFlow { ime.getBottom(density) to height }.collectLatest { (keyboard, _) ->
            if (keyboard == 0) {
                maxLines = INPUT_MAX_LINES
                return@collectLatest
            }
            // 高さが変わった直後は配置がまだ古いので、1 フレーム待つ
            withFrameNanos {}
            requester.bringIntoView()
            withFrameNanos {}
            // 送り終えても切れているなら、残った高さに入りきっていない。減らすと高さが変わり、もう一度ここへ来る
            val coordinates = placed[0]?.takeIf { it.isAttached } ?: return@collectLatest
            if (coordinates.boundsInWindow().height < coordinates.size.height - 1 && maxLines > 1) maxLines--
        }
    }
    Column(
        modifier = Modifier
            .bringIntoViewRequester(requester)
            .onSizeChanged { height = it.height }
            .onPlaced { placed[0] = it },
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        OutlinedTextField(
            value = input.draft,
            onValueChange = onDraftChange,
            enabled = !input.sending,
            placeholder = { Text(stringResource(R.string.comment_hint)) },
            maxLines = maxLines,
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused },
        )
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md, Alignment.End),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            if (input.showsLength) {
                Text(
                    text = stringResource(R.string.comment_length, input.trimmed.length),
                    style = MaterialTheme.typography.bodySmall,
                    color = if (input.isTooLong) MaterialTheme.colorScheme.error else Color.Unspecified,
                )
            }
            SendButton(isSending = input.sending, enabled = canSend, onClick = onSend)
        }
    }
}

@Composable
private fun SendButton(isSending: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val description = stringResource(R.string.comment_send_a11y)
    Button(onClick = onClick, enabled = enabled, modifier = Modifier.semantics { contentDescription = description }) {
        if (isSending) {
            CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp, color = LocalContentColor.current)
        } else {
            Text(stringResource(R.string.feedback_send), modifier = Modifier.clearAndSetSemantics {})
        }
    }
}

/** 欄の行数の上限（iOS と同じ）。超えたら欄の中で送る。 */
private const val INPUT_MAX_LINES = 4
