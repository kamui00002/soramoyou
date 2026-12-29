// ⭐️ ホームの 2 つのフィードと、めくりが止まった側の判定（android-for-you 要件 1.4・2.3）
package com.yoshidometoru.soramoyou.feature.foryou

import kotlin.math.abs

/** ホームの 2 つのフィード。並びは、切り替えとページの順。 */
internal enum class HomeFeedSegment { ALL, FOR_YOU }

/** ページの中心からのずれが、これ以上なら止まったとみなさない。 */
private const val SETTLED_OFFSET = 0.01f

/**
 * めくりが止まった側。まだ決まらなければ null。
 *
 * @param isScrolling 指・はじき・プログラムのどれかで動いている。
 * @param tapping 切り替えを押した後の動きの、途中の数。
 * @param aligned 画面が最後に合わせた側が、選んだ側と同じか。押した直後の、動き始める前のすき間を見分ける
 *   （このすき間に前の動きが止まると、古い側を「めくった」と取り違える）。
 * @param offsetFraction いまのページの中心からのずれ。
 * @param page いまのページの番号。
 */
internal fun settledSegmentOf(isScrolling: Boolean, tapping: Int, aligned: Boolean, offsetFraction: Float, page: Int): HomeFeedSegment? {
    if (isScrolling || tapping > 0 || !aligned || abs(offsetFraction) >= SETTLED_OFFSET) return null
    return HomeFeedSegment.entries.getOrNull(page)
}
