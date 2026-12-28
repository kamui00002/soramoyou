// ⭐️ 投稿詳細のコメントの差し込み口（組4 の土台。中身はコメントの PR が書く）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.runtime.Composable
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.detail.PostCommentsSlot
import com.yoshidometoru.soramoyou.feature.detail.PostDetailUiState

/**
 * 投稿詳細に差し込むコメント。まだ中身が無いので、いつも null。
 *
 * @param state 投稿詳細の状態。読み込み中・失敗の間も毎回呼ばれるので、投稿を表示できたときだけ読み始める。
 * @param onOpenAuthor コメントした人のプロフィールを開く。
 * @param onClose 投稿詳細を閉じる（投稿の持ち主をブロックしたとき）。
 */
@Composable
internal fun postCommentsSlot(
    container: AppContainer,
    state: PostDetailUiState,
    onOpenAuthor: (Uid) -> Unit,
    onClose: () -> Unit,
): PostCommentsSlot? = null
