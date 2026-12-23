// ⭐️ ギャラリーの画面（組1 では見出しだけ。中身は組2。iOS: Views/GalleryView.swift）
package com.yoshidometoru.soramoyou.feature.gallery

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
 * ギャラリーの画面。
 *
 * @param onOpenPost 投稿の詳細を開く（組2 の一覧が使う）。
 */
@Composable
fun GalleryScreen(onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier = modifier.fillMaxSize()) {
        Text(
            text = stringResource(R.string.gallery_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        )
    }
}
