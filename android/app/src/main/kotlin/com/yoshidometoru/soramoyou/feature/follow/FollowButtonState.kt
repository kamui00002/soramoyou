// ⭐️ フォローのボタンに何を出すかを決める（Android のフォロー。要件 1.1〜1.3・1.14・4.1〜4.4・4.9・8.2）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.annotation.StringRes
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import com.yoshidometoru.soramoyou.data.repository.ExactFollow

/** フォローのボタンの状態。プロフィール・一覧の行・タグ詳細で使う。 */
sealed interface FollowButtonState {
    /** ボタンを出さない。 */
    data object Hidden : FollowButtonState

    /** 状態を読んでいる途中。「フォロー」とも「フォロー中」とも出さない。 */
    data object Checking : FollowButtonState

    /** 状態を読めなかった。未フォローとは決めつけない。 */
    data object Unavailable : FollowButtonState

    /** 状態が分かっている。[busy] は、この相手への書き込みの通信中。 */
    data class Ready(val isFollowing: Boolean, val busy: Boolean) : FollowButtonState
}

/**
 * [target] をフォローできるか。フォローの書き込みが有効（[enabled]）で、ログイン中（[self]）で、相手が他人で、
 * フォロー文書の ID を作れるときだけ true。文書の ID は 2 つの uid をつなぐので、つないだ後の長さも見る。
 */
fun canFollow(enabled: Boolean, self: Uid?, target: Uid): Boolean =
    enabled && self != null && self != target &&
        DocRef.isUsableId(self.value) && DocRef.isUsableId(target.value) &&
        DocRef.isUsableId("${self.value}_${target.value}")

/**
 * ボタンの状態を、上から順に決める。
 *
 * @param canFollow [com.yoshidometoru.soramoyou.feature.follow.canFollow] の答え。
 * @param exact 1 人ずつ確かめた状態（まだなら null）。
 * @param since 画面が読み始めた時点の番号（FollowStateStore.mark）。これより後に確かめた [exact] だけを使う。
 * @param listed 自分のフォロー中の一覧に入っていたか（一覧の行だけ。読めていない間とプロフィールでは null）。
 * @param loadFailed 読めなかったか。
 * @param busy この相手への書き込みの通信中か。
 */
fun followButtonStateOf(
    canFollow: Boolean,
    exact: ExactFollow?,
    since: Long,
    listed: Boolean?,
    loadFailed: Boolean,
    busy: Boolean,
): FollowButtonState = when {
    !canFollow -> FollowButtonState.Hidden
    exact != null && exact.revision > since -> FollowButtonState.Ready(exact.isFollowing, busy)
    listed != null -> FollowButtonState.Ready(listed, busy)
    loadFailed -> FollowButtonState.Unavailable
    else -> FollowButtonState.Checking
}

/** 状態が分かっているボタンの文言。「フォローバック」は自分のフォロワー一覧だけに出す（相手がフォローしてくれていると分かるのは、そこだけなので）。 */
@StringRes
fun followLabelOf(isFollowing: Boolean, isOwnFollowersList: Boolean): Int = when {
    isFollowing -> R.string.follow_following
    isOwnFollowersList -> R.string.follow_back
    else -> R.string.follow_action
}
