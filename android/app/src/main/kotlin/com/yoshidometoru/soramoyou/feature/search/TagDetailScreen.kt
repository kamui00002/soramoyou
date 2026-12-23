// ⭐️ タグ詳細の画面（組1 では戻ると見出しだけ。中身は組2。iOS: Views/TagDetailView.swift）
package com.yoshidometoru.soramoyou.feature.search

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
 * タグ詳細の画面。
 *
 * @param tag `#` を含まないタグ。
 * @param onOpenPost 投稿の詳細を開く（組2 の一覧が使う）。
 */
@Composable
fun TagDetailScreen(tag: String, onBack: () -> Unit, onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(R.string.tag_detail_title, tag),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        )
    }
}
