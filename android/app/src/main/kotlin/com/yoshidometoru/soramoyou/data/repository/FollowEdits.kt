// ⭐️ 人かタグのフォロー・解除に成功した回数（組4 の土台。「あなた向け」が読み直しの要否を決める）
package com.yoshidometoru.soramoyou.data.repository

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/**
 * この端末で人かタグのフォロー・解除に成功した回数。アプリ全体で 1 つ。読み始めたときの値と違えば、読み直しが要る。
 *
 * [FollowStateStore.changes] は人だけで、後から集め始めると届かない。番号なら、読み込みの途中で変わった分も取りこぼさない。
 * 進めるのは、[DefaultFollowStateStore] と [DefaultTagFollowRepository] だけ。ログアウトでは戻さない（読む側は、違うかどうかだけを見る）。
 */
class FollowEdits {
    private val state = MutableStateFlow(0L)

    /** いまの回数。 */
    val revision: StateFlow<Long> = state.asStateFlow()

    internal fun bump() = state.update { it + 1 }
}
