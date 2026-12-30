// ⭐️ お気に入りの差し込み口：カードと詳細の 🔖・プロフィールの入口（android-favorites 要件 2・7.6）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.data.remote.write.WriteGate
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.calendar.ProfileEntryCard
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark
import com.yoshidometoru.soramoyou.feature.follow.FollowNoticeDialog
import com.yoshidometoru.soramoyou.feature.root.mainScope

/** 🔖 を押した場所。[raw] は計測 `favorite_toggled` の `source` の値（iOS と同じ）。 */
enum class FavoriteSource(val raw: String) {
    HOME_CARD("home_card"),
    TAG_DETAIL("tag_detail"),
    POST_DETAIL("post_detail"),
}

/** カードと詳細に出す 🔖。お気に入りの書き込みが無効なビルドでは null（置く側は、今の部品をそのまま出す）。 */
@Composable
internal fun favoriteBookmark(container: AppContainer, source: FavoriteSource): PostBookmark? = ifFavoritesEnabled(container.writeGate) {
    // 戻る履歴の 1 枚ごとに 1 つ。だから失敗の知らせは、押した画面にだけ出る
    val viewModel: FavoriteBookmarkViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                FavoriteBookmarkViewModel(container.favorites.states, container.analytics, container.currentUid, source, mainScope())
            }
        },
    )
    // 描き直しのたびに別の物を返すと、カードが毎回作り直しの対象になるので、同じ物を返す
    remember(viewModel) {
        PostBookmark(
            button = { post ->
                val known by viewModel.known.collectAsStateWithLifecycle()
                FavoriteButton(isSaved = known[post.postId]?.isSaved == true, onClick = { viewModel.toggle(post) })
            },
            notice = { FavoriteFailureNotice(viewModel) },
        )
    }
}

/** 自分のプロフィールの「私のお気に入りの空」の入口（iOS: Views/ProfileView.swift）。お気に入りの書き込みが無効なビルドでは null。 */
@Composable
internal fun favoritesProfileEntry(container: AppContainer, onOpen: () -> Unit): (@Composable (Modifier) -> Unit)? =
    favoritesEntryOf(container.writeGate, onOpen)

/** [favoritesProfileEntry] の中身。単体テストから呼べるように、Compose の外に出してある。 */
internal fun favoritesEntryOf(writeGate: WriteGate, onOpen: () -> Unit): (@Composable (Modifier) -> Unit)? =
    // 型を書かないと、中の関数の型が推論されず組めない
    ifFavoritesEnabled<@Composable (Modifier) -> Unit>(writeGate) {
        { modifier -> ProfileEntryCard(icon = BookmarkOutlined, label = stringResource(R.string.favorites_title), onClick = onOpen, modifier = modifier) }
    }

/** お気に入りの書き込みが有効なビルドでだけ [create] を呼ぶ。無効なら null を返し、部品も ViewModel も作らない。 */
internal inline fun <T : Any> ifFavoritesEnabled(writeGate: WriteGate, create: () -> T): T? =
    if (writeGate.isEnabled(WriteCapability.FAVORITE)) create() else null

/** 保存と解除の失敗の知らせ。画面が表示されているかも、ここで [viewModel] に伝える。 */
@Composable
private fun FavoriteFailureNotice(viewModel: FavoriteBookmarkViewModel) {
    val failure by viewModel.failure.collectAsStateWithLifecycle()
    val activity = LocalActivity.current
    LifecycleStartEffect(viewModel) {
        viewModel.onShown(true)
        // 回転などの構成の変更では、画面を作り直すだけで見えたままなので、「表示していない」にしない（その間の失敗を捨てない）
        onStopOrDispose { if (activity?.isChangingConfigurations != true) viewModel.onShown(false) }
    }
    failure?.let { FollowNoticeDialog(title = stringResource(it), message = null, onDismiss = viewModel::dismissFailure) }
}
