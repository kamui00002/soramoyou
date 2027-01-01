// ⭐️ 🔖 を押したときの、失敗の知らせと計測（android-favorites 要件 1・7.11・8）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.annotation.StringRes
import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.FavoriteOutcome
import com.yoshidometoru.soramoyou.data.repository.FavoriteStateStore
import com.yoshidometoru.soramoyou.data.repository.KnownFavorite
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FavoriteEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 1 つの画面（戻る履歴の 1 枚）の 🔖。保存の状態は [store] が全画面で共有し、ここは押した画面だけの知らせと計測を持つ。
 * 失敗を押した画面で受け取るので、同じ投稿を 2 つの画面が出していても、知らせは押した側にだけ出る。
 *
 * @param source 押した場所。計測に送る。
 */
internal class FavoriteBookmarkViewModel(
    private val store: FavoriteStateStore,
    private val analytics: AnalyticsFacade,
    private val currentUid: () -> Uid?,
    private val source: FavoriteSource,
    private val scope: CoroutineScope,
) : ViewModel(scope) {

    /** 分かっている保存の状態。無い投稿は未保存として出す。 */
    val known: StateFlow<Map<PostId, KnownFavorite>> = store.known

    private val mutableFailure = MutableStateFlow<Int?>(null)

    /** 出している失敗の見出し（文字列リソース）。1 つだけ持ち、次の失敗が来たら新しい方に替える。 */
    val failure: StateFlow<Int?> = mutableFailure.asStateFlow()

    /** この画面が表示されているか。 */
    private var shown = false

    /** [post] の保存と解除を切り替える。画面を離れても、書き込みと計測は最後まで行う。 */
    fun toggle(post: PostView) {
        val isOwnPost = post.userId == currentUid()
        scope.launch {
            val outcome = withContext(NonCancellable) {
                store.toggle(post.postId).also { if (it is FavoriteOutcome.Done) logToggled(it.isSaved, isOwnPost) }
            }
            // 表示していない間に届いた失敗は捨てる（溜めておくと、戻ったときに何の失敗か分からない知らせが出る）
            // NonCancellable を抜けただけでは取り消しに気づかないので、閉じた画面かどうかも自分で見る
            if (outcome is FavoriteOutcome.Failed && shown && isActive) mutableFailure.value = failureTitleOf(outcome.desired)
        }
    }

    /** 画面が表示された・表示されなくなった。 */
    fun onShown(shown: Boolean) {
        this.shown = shown
    }

    /** 失敗の知らせを閉じた。 */
    fun dismissFailure() {
        mutableFailure.value = null
    }

    private fun logToggled(isSaved: Boolean, isOwnPost: Boolean) {
        analytics.logEvent(
            EventName.FAVORITE_TOGGLED,
            mapOf(
                FavoriteEventParam.IS_FAVORITED to ParamValue.B(isSaved),
                FavoriteEventParam.SOURCE to ParamValue.S(source.raw),
                FavoriteEventParam.IS_OWN_POST to ParamValue.B(isOwnPost),
            ),
        )
    }
}

/** 望んだ状態にできなかったときの見出し。[desired] は、保存しようとしたか。 */
@StringRes
private fun failureTitleOf(desired: Boolean): Int = if (desired) R.string.favorites_add_failed else R.string.favorites_remove_failed
