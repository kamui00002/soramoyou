// ⭐️ 投稿詳細に差し込むコメントの型（組4 の土台）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier

/**
 * 投稿詳細に差し込むコメント。[count] と [section] が置かれるのは、投稿を表示できたときだけ。
 *
 * @property count いいねの横の件数。
 * @property section 投稿のカードの下に置く欄。受け取る Modifier はガラスの面で、根に付ける。縦に送る面の中に置かれるので、
 *   StateContents.kt の 4 つの表示は中に置けない（例外になる）。
 * @property overlay 確認・ブロック・失敗などのダイアログ。画面に 1 つだけ置く。
 */
class PostCommentsSlot(
    val count: @Composable () -> Unit,
    val section: @Composable (surface: Modifier) -> Unit,
    val overlay: @Composable () -> Unit,
)
