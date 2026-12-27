// ⭐️ タグ詳細の、タグのフォローの状態（Android のフォロー。要件 6・9.13）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.repository.TagFollowRepository
import com.yoshidometoru.soramoyou.data.repository.TagFollowWrite
import com.yoshidometoru.soramoyou.feature.follow.FollowAction
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowFailureText
import com.yoshidometoru.soramoyou.feature.follow.followFailureText
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FollowEventParam
import com.yoshidometoru.soramoyou.platform.ParamValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** タグのフォローを押した後に知らせること。 */
sealed interface TagFollowNotice {
    /** フォローできるタグの上限に達していたので、書かなかった。 */
    data object LimitReached : TagFollowNotice

    /** 失敗した。 */
    data class Failed(val text: FollowFailureText) : TagFollowNotice
}

/**
 * タグ詳細の ViewModel が 1 つ持つ、タグのフォローの状態。投稿の一覧とは別に動くので、一覧が読み込み中・0 件・失敗でも使える。
 *
 * 画面どうしで状態は共有しない。押すたびにサーバーで確かめ、望む状態で書くので、表示が古くても逆の向きには書かない。
 *
 * @param tag `#` を含まないタグ。受け取った文字を変えずに渡す。
 * @param enabled タグのフォローを使えるか（書き込みが有効で、ログイン中）。false なら読まず、ボタンも出さない。
 * @param scope 持ち主の ViewModel の viewModelScope。
 */
class TagFollowController(
    private val tag: String,
    private val repository: TagFollowRepository,
    private val analytics: AnalyticsFacade,
    private val isOnline: StateFlow<Boolean>,
    enabled: Boolean,
    private val scope: CoroutineScope,
) {

    private val mutableState = MutableStateFlow<FollowButtonState>(if (enabled) FollowButtonState.Checking else FollowButtonState.Hidden)

    /** ボタンの状態。 */
    val state: StateFlow<FollowButtonState> = mutableState.asStateFlow()

    private val mutableNotice = MutableStateFlow<TagFollowNotice?>(null)

    /** 直前に押した結果の知らせ。閉じるか、次に押したら null。 */
    val notice: StateFlow<TagFollowNotice?> = mutableNotice.asStateFlow()

    init {
        if (enabled) load()
    }

    /** 読めなかった後に、フォローの状態だけを読み直す。 */
    fun retry() {
        if (mutableState.value != FollowButtonState.Unavailable) return
        mutableState.value = FollowButtonState.Checking
        load()
    }

    /** 望む状態 [desired] にそろえる。画面を離れても、書き込みと計測は最後まで行う。 */
    fun setFollowing(desired: Boolean) {
        val before = mutableState.value
        if (before !is FollowButtonState.Ready || before.busy || !isOnline.value) return
        mutableNotice.value = null
        mutableState.value = before.copy(busy = true)
        scope.launch {
            val result = withContext(NonCancellable) {
                repository.setFollowing(tag, desired).also { if (it is AppResult.Ok) logToggled(it.value) }
            }
            mutableState.value = when (result) {
                is AppResult.Ok -> FollowButtonState.Ready(isFollowing = result.value == TagFollowWrite.FOLLOWED, busy = false)
                is AppResult.Err -> before
            }
            mutableNotice.value = when (result) {
                is AppResult.Ok -> TagFollowNotice.LimitReached.takeIf { result.value == TagFollowWrite.LIMIT_REACHED }
                is AppResult.Err -> {
                    val action = if (desired) FollowAction.FOLLOW_TAG else FollowAction.UNFOLLOW_TAG
                    TagFollowNotice.Failed(followFailureText(action, result.error))
                }
            }
        }
    }

    /** 知らせを閉じた。 */
    fun dismissNotice() {
        mutableNotice.value = null
    }

    private fun load() {
        scope.launch {
            mutableState.value = when (val result = repository.isFollowing(tag)) {
                is AppResult.Ok -> FollowButtonState.Ready(isFollowing = result.value, busy = false)
                is AppResult.Err -> {
                    analytics.logError(result.error, "TagFollowController.load")
                    FollowButtonState.Unavailable
                }
            }
        }
    }

    /** 成功を送る。上限で書かなかったときは送らない。タグの文字は送らない。 */
    private fun logToggled(write: TagFollowWrite) {
        val value = when (write) {
            TagFollowWrite.FOLLOWED -> FollowEventParam.STATE_FOLLOWED
            TagFollowWrite.UNFOLLOWED -> FollowEventParam.STATE_UNFOLLOWED
            TagFollowWrite.LIMIT_REACHED -> return
        }
        analytics.logEvent(EventName.TAG_FOLLOW_TOGGLED, mapOf(FollowEventParam.STATE to ParamValue.S(value)))
    }
}
