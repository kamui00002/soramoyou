// ⭐️ 空カレンダーの画面（組1 では戻ると見出しだけ。中身は組2。iOS: Views/SkyCalendarDiaryView.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 自分の空カレンダーの画面。
 *
 * @param onOpenPost 投稿の詳細を開く（組2 の日ごとの一覧が使う）。
 */
@Composable
fun SkyCalendarScreen(onBack: () -> Unit, onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(R.string.calendar_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        )
    }
}
