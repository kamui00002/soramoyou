// ⭐️ フォローの一覧の種類・行・ページ・書き込みの結果の型（Android のフォロー。要件 3.1・3.15）
package com.yoshidometoru.soramoyou.data.model

import androidx.annotation.Keep
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.read.RawCursor

/**
 * フォローの一覧の種類。
 *
 * 行き先（FollowListRoute）の引数に使う。Navigation は列挙の型を名前から探すので、R8 に名前を変えさせない（@Keep）。
 *
 * @property analyticsValue 計測の `list_type` に送る値。
 */
@Keep
enum class FollowListKind(val analyticsValue: String) {
    /** ある人をフォローしている人の一覧。 */
    FOLLOWERS("followers"),

    /** ある人がフォローしている人の一覧。 */
    FOLLOWING("following"),
}

/** フォロー・解除・フォロワー削除の結果。[UNCHANGED] は、すでに望む状態だったので何も書いていない。 */
enum class FollowWrite { CHANGED, UNCHANGED }

/**
 * 一覧の 1 行。
 *
 * @property followId フォロー文書の ID。
 * @property uid 行に出す相手（フォロワーの一覧ならフォローした人、フォロー中の一覧ならフォローされた人）。
 */
data class FollowRow(val followId: String, val uid: Uid)

/**
 * 一覧の 1 ページ。
 *
 * @property rows このページの行。変換できない文書は含まないので、届いた件数より少ないことがある。
 * @property next 続きの起点。
 * @property reachedEnd 続きが無いか。行の数ではなく、届いた文書の数で決める。
 */
data class FollowPage(val rows: List<FollowRow>, val next: RawCursor?, val reachedEnd: Boolean)
