// ⭐️ 投稿詳細のコメントの差し込み口（android-comments 要件 1.1・6.10・7.2）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.repository.DefaultCommentRepository
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.detail.PostCommentsSlot
import com.yoshidometoru.soramoyou.feature.detail.PostDetailUiState
import com.yoshidometoru.soramoyou.feature.root.mainScope
import kotlinx.coroutines.flow.first

/**
 * 投稿詳細に差し込むコメント。コメントの書き込みが無効なビルドでは null（読み取りもしない）。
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
): PostCommentsSlot? {
    if (!container.writeGate.isEnabled(WriteCapability.COMMENT)) return null
    val viewModel: CommentsViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                CommentsViewModel(
                    repository = DefaultCommentRepository(
                        container.firestoreWriteGateway,
                        container.firestoreReader,
                        container.analytics,
                        container.inFlightWrites,
                        container.remoteImageUrls,
                        container.currentUid,
                    ),
                    blockListRepository = container.blockListRepository,
                    authorProfileCache = container.authorProfileCache,
                    moderationRepository = container.moderationRepository,
                    writeGate = container.writeGate,
                    analytics = container.analytics,
                    isOnline = container.networkMonitor.isOnline,
                    currentUid = container.currentUid,
                    blockedUsers = container.blockedUsers,
                    savedState = createSavedStateHandle(),
                    scope = mainScope(),
                )
            }
        },
    )
    val post = (state as? PostDetailUiState.Loaded)?.post
    LaunchedEffect(viewModel, post) { post?.let(viewModel::onPost) }
    // 持ち主をブロックすると、詳細は先に「表示できません」へ変わりうる。欄の中に置くと消えて動かないので、ここに置く
    val currentOnClose by rememberUpdatedState(onClose)
    LaunchedEffect(viewModel) {
        viewModel.state.first { it.isOwnerBlocked }
        currentOnClose()
    }
    val currentOnOpenAuthor by rememberUpdatedState(onOpenAuthor)
    return remember(viewModel) {
        PostCommentsSlot(
            count = {
                val comments by viewModel.state.collectAsStateWithLifecycle()
                CommentCountLabel(comments.count.shown)
            },
            section = { surface -> CommentSection(viewModel, onOpenAuthor = { currentOnOpenAuthor(it) }, surface = surface) },
            overlay = { CommentDialogs(viewModel) },
        )
    }
}
