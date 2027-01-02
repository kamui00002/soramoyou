// ⭐️ 投稿情報の段の「気分」：気分・枠のスタイル・額縁のひとこと（気分フレーム）
package com.yoshidometoru.soramoyou.feature.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.rules.TextLimits
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 気分（5 つ・もう一度押すと外れる）と、選んでいる間だけ出す枠のスタイル（3 つ）・額縁のひとこと。
 * 額縁の見本は、この欄のすぐ上のプレビュー（[EditedPhotoPreview]）に付く。名前は iOS と同じ [Mood.displayName]・[FrameStyle.displayName]。
 *
 * ひとことは上限を超えても黙って切らず、案内を出して投稿ボタンを押せなくする（キャプションと同じ）。
 */
@Composable
internal fun MoodSection(
    mood: Mood?,
    frameStyle: FrameStyle,
    frameCaption: String,
    frameCaptionLength: Int,
    isFrameCaptionTooLong: Boolean,
    enabled: Boolean,
    onToggleMood: (Mood) -> Unit,
    onSelectFrameStyle: (FrameStyle) -> Unit,
    onFrameCaptionChange: (String) -> Unit,
) {
    Text(
        text = stringResource(R.string.compose_mood_label),
        style = MaterialTheme.typography.titleMedium,
        modifier = Modifier.semantics { heading() },
    )
    Text(text = stringResource(R.string.compose_mood_hint), style = MaterialTheme.typography.bodySmall)
    Choices {
        Mood.entries.forEach { item ->
            // もう一度押すと外れるので、ラジオボタンとは読ませない
            ChoiceBox(label = item.displayName, selected = item == mood, enabled = enabled, role = Role.Button, onClick = { onToggleMood(item) })
        }
    }
    if (mood == null) return

    Text(text = stringResource(R.string.compose_frame_style_label), style = MaterialTheme.typography.titleSmall)
    Choices {
        FrameStyle.entries.forEach { style ->
            ChoiceBox(label = style.displayName, selected = style == frameStyle, enabled = enabled, onClick = { onSelectFrameStyle(style) })
        }
    }
    OutlinedTextField(
        value = frameCaption,
        onValueChange = onFrameCaptionChange,
        enabled = enabled,
        singleLine = true,
        label = { Text(stringResource(R.string.compose_frame_caption_label)) },
        modifier = Modifier.fillMaxWidth(),
        supportingText = { Text(stringResource(R.string.compose_count, frameCaptionLength, TextLimits.FRAME_CAPTION_MAX)) },
        isError = isFrameCaptionTooLong,
    )
    if (isFrameCaptionTooLong) Notice(stringResource(R.string.compose_frame_caption_too_long))
    Text(text = stringResource(R.string.compose_mood_not_in_draft), style = MaterialTheme.typography.bodySmall)
}

@Composable
private fun Choices(content: @Composable () -> Unit) {
    FlowRow(
        modifier = Modifier.selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) { content() }
}
