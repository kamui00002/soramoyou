// ⭐️ 検索の画面（組1 では見出しだけ。中身は組2。iOS: Views/SearchView.swift）
package com.yoshidometoru.soramoyou.feature.search

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 検索の画面。
 *
 * @param onOpenPost 投稿の詳細を開く（組2 の検索結果が使う）。
 */
@Composable
fun SearchScreen(onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier = modifier.fillMaxSize()) {
        Text(
            text = stringResource(R.string.search_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        )
    }
}
