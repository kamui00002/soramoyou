// ⭐️ 投稿の操作の行：いいね・件数・🔖 を横に並べる（組4 の土台）
package com.yoshidometoru.soramoyou.ui.component

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/** 投稿の操作を横に並べる。文字 200% などで入りきらなければ、次の行へ折り返す（どれも押せるままにする）。 */
@Composable
fun PostActionRow(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    FlowRow(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        content()
    }
}
