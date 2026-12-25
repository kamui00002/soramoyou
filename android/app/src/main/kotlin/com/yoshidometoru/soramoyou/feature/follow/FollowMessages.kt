// ⭐️ フォローの操作の失敗から、画面に出す文への対応（Android のフォロー。要件 1.11・1.12）
package com.yoshidometoru.soramoyou.feature.follow

import androidx.annotation.StringRes
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes

/**
 * 失敗を知らせる操作。
 *
 * @property failureTitle 失敗の見出し。
 */
enum class FollowAction(@param:StringRes val failureTitle: Int) {
    FOLLOW(R.string.follow_failed),
    UNFOLLOW(R.string.unfollow_failed_title),
    REMOVE_FOLLOWER(R.string.follower_remove_failed_title),
    FOLLOW_TAG(R.string.tag_follow_failed_title),
    UNFOLLOW_TAG(R.string.tag_unfollow_failed_title),
}

/** 失敗の見出しと理由。[reason] が null なら、見出しだけを出す。 */
data class FollowFailureText(@param:StringRes val title: Int, @param:StringRes val reason: Int?)

/**
 * [action] の失敗 [error] の文。
 * フォローが権限の拒否になったときは理由を付けない。相手にブロックされていることが、文から分からないようにするため。
 */
fun followFailureText(action: FollowAction, error: AppError): FollowFailureText = FollowFailureText(
    title = action.failureTitle,
    reason = if (action == FollowAction.FOLLOW && error == AppError.PermissionDenied) null else feedErrorMessageRes(error),
)
