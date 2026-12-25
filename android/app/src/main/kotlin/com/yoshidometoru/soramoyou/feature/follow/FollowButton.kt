// ⭐️ フォローのボタンと、読めなかったとき・オフラインの案内（Android のフォロー。要件 1.2・1.3・1.8・9.1・9.3・9.4・9.6〜9.9）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import com.yoshidometoru.soramoyou.R

/**
 * フォローする相手の種類。読み上げの文（押すと起こること）を選ぶのに使う。
 *
 * @property followDescription 未フォローのときの読み上げ（差し込みは名前かタグ）。
 * @property unfollowDescription フォロー中のときの読み上げ。
 */
enum class FollowTargetKind(@param:StringRes val followDescription: Int, @param:StringRes val unfollowDescription: Int) {
    USER(R.string.follow_a11y_follow, R.string.follow_a11y_unfollow),
    TAG(R.string.tag_follow_a11y_follow, R.string.tag_follow_a11y_unfollow),
}

/**
 * ボタンの見え方と読み上げ。
 *
 * @property label ボタンの文言。
 * @property enabled 押せるか。
 * @property filled 塗りにするか（未フォローだけ。ほかは枠だけ）。
 * @property description 読み上げ（差し込みは名前かタグ）。null なら [label] をそのまま読ませる。
 * @property status 状態としての読み上げ（通信中だけ）。
 */
data class FollowButtonLook(
    @param:StringRes val label: Int,
    val enabled: Boolean,
    val filled: Boolean,
    @param:StringRes val description: Int?,
    @param:StringRes val status: Int?,
)

/**
 * [state] の見え方を決める。null ならボタンを出さない。
 *
 * @param locked 画面の都合で押せなくするか（プロフィールは、ブロックの送信中に true にする）。
 */
fun followButtonLookOf(
    state: FollowButtonState,
    kind: FollowTargetKind,
    isOnline: Boolean,
    isOwnFollowersList: Boolean = false,
    locked: Boolean = false,
): FollowButtonLook? = when (state) {
    FollowButtonState.Hidden -> null
    FollowButtonState.Checking -> FollowButtonLook(R.string.follow_checking, enabled = false, filled = false, description = null, status = null)
    FollowButtonState.Unavailable -> FollowButtonLook(R.string.follow_unavailable, enabled = false, filled = false, description = null, status = null)
    is FollowButtonState.Ready -> FollowButtonLook(
        label = followLabelOf(state.isFollowing, isOwnFollowersList),
        enabled = isOnline && !state.busy && !locked,
        filled = !state.isFollowing,
        description = if (state.isFollowing) kind.unfollowDescription else kind.followDescription,
        status = if (state.busy) R.string.follow_in_progress else null,
    )
}

/**
 * フォローのボタン。プロフィール・一覧の行・タグ詳細で使う。
 *
 * - フォロー中と未フォローで部品を取り替えず、同じ [Button] の色と枠だけを変える（取り替えると、押した後に TalkBack の位置が外れうる）
 * - 押せる範囲は [Button] が 48dp を確保する（material3 1.4.0 の押せる Surface。Glass.kt の説明）。高さは固定しない（文字 200% で欠けないように）
 * - 変化は、ボタン自身を読み上げる領域にして伝える。[announceLoading] が false なら、1 回押すまでは領域にしない
 *
 * 描画・大きさ・TalkBack の読み上げは、端末では未確認（android-follow のタスク 12.3・12.4）。
 *
 * @param name 読み上げに入れる相手の名前かタグ。
 * @param onSetFollowing 押したときに、望む状態（フォローするなら true）を渡す。
 * @param announceLoading 状態を読み終えたことも読み上げるか。一覧の行は false にする（全ての行が一度に読まれるのを防ぐ）。
 */
@Composable
fun FollowButton(
    state: FollowButtonState,
    kind: FollowTargetKind,
    name: String,
    isOnline: Boolean,
    onSetFollowing: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    isOwnFollowersList: Boolean = false,
    locked: Boolean = false,
    announceLoading: Boolean = true,
) {
    val look = followButtonLookOf(state, kind, isOnline, isOwnFollowersList, locked) ?: return
    var pressed by remember { mutableStateOf(false) }
    val description = look.description?.let { stringResource(it, name) }
    val status = look.status?.let { stringResource(it) }
    Button(
        onClick = {
            if (state is FollowButtonState.Ready) {
                pressed = true
                onSetFollowing(!state.isFollowing)
            }
        },
        enabled = look.enabled,
        colors = if (look.filled) ButtonDefaults.buttonColors() else ButtonDefaults.outlinedButtonColors(),
        border = if (look.filled) null else ButtonDefaults.outlinedButtonBorder(look.enabled),
        elevation = null,
        modifier = modifier.semantics {
            if (description != null) contentDescription = description
            if (status != null) stateDescription = status
            if (announceLoading || pressed) liveRegion = LiveRegionMode.Polite
        },
    ) {
        // 読み上げの文を付けたときは、中の文言を読ませない（「…」のメニューのボタンと同じ書き方。二重に読ませない）
        Text(stringResource(look.label), modifier = if (description != null) Modifier.clearAndSetSemantics {} else Modifier)
    }
}

/** フォローの状態を読めなかったときの文と「再試行」。置く場所は画面が決める。オフラインの間は、ほかの再試行と同じく押せない。 */
@Composable
fun FollowLoadFailedNotice(isOnline: Boolean, onRetry: () -> Unit, modifier: Modifier = Modifier) {
    Column(modifier = modifier) {
        Text(
            text = stringResource(R.string.follow_load_failed),
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
        TextButton(onClick = onRetry, enabled = isOnline) { Text(stringResource(R.string.action_retry)) }
    }
}

/** オフラインのためフォローの操作ができないことの案内。オンラインの間は何も出さない。置く場所は画面が決める。 */
@Composable
fun FollowOfflineNotice(isOnline: Boolean, modifier: Modifier = Modifier) {
    if (isOnline) return
    Text(
        text = stringResource(R.string.follow_offline),
        style = MaterialTheme.typography.bodySmall,
        modifier = modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
}
