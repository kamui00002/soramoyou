// ⭐️ ホームに差し込む「今日のおすすめのそらもよう」の口（組1。中身は組2。行き先は持たない）
package com.yoshidometoru.soramoyou.feature.dailypick

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.mainScope

/**
 * ホームの「今日のおすすめのそらもよう」のカード（iOS: Views/DailyPickCardView.swift）。決まっているときだけ返す。
 *
 * 出すものが無ければ null を返し、置く側は場所も作らない（空の項目を一覧に足すと、読み上げの件数が変わる）。読み込みはこの関数の中で行う
 * （ホームの 1 枚が出ている間ずっと合成に入っているので、出すものが無くても動く。iOS が、サイズゼロのカードでは読み込みが
 * 保証されないので呼び出し側で読むのと同じ事情）。
 * 返す中身が受け取る Modifier は、置く側のカードの面（ガラス）。ガラスの部品はこのファイルから参照できないので
 * （ScreenStyleSourceTest）、カードの根にそのまま付ける。
 *
 * 状態は、ホームの履歴の 1 枚が持つ ViewModel にある。詳細を開いて戻っても、回転しても、タブを行き来して戻っても、
 * 読み直さず、計測も重ねて送らない（同じ日の鍵では `shown` と `unavailable` は 1 回。[DailyPickSessionLog]）。
 * 読み直すのは、アプリに戻ったとき（日をまたいでいれば新しい日の 1 枚に替わる）と、引っ張って更新したときだけ。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenPost 押したとき。その投稿の詳細を開く。
 */
@Composable
internal fun dailyPickHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenPost: (PostId) -> Unit,
): (@Composable (Modifier) -> Unit)? {
    val viewModel: DailyPickViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                DailyPickViewModel(
                    FirestoreDailyPickReader(container.firestoreReader, container.reportUnreadableDocument),
                    container.postReadRepository,
                    container.blockListRepository,
                    container.authorProfileCache,
                    container.analytics,
                    container.authRepository.session,
                    mainScope(),
                    container.blockedUsers,
                    container.deletedPosts.events,
                    reportUnreadable = container.reportUnreadableDocument,
                )
            }
        },
    )
    // 引っ張って更新した回数が変わったら取り直す（最初の 1 回と、回転で作り直された後の同じ回数は普通の読み込み）
    LaunchedEffect(refreshCount) { viewModel.onRefreshCount(refreshCount) }
    // 画面に戻ったとき・アプリに戻ったときの読み直し。同じ日・同じ人で終わっていれば何もしない（読み取りは増えない）
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.load() }
    val item by viewModel.item.collectAsStateWithLifecycle()
    val current = item ?: return null
    return { modifier ->
        DailyPickCard(
            item = current,
            onClick = {
                viewModel.recordTapped()
                onOpenPost(current.post.postId)
            },
            modifier = modifier,
        )
    }
}
