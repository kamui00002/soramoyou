package com.yoshidometoru.soramoyou

import android.view.View

/** CI の壊す試験。minSdk 26 より新しい API（31）を守りなしで呼び、lint の NewApi のエラーを作る。確かめたら消す。 */
internal fun ciBreakLint(view: View) = view.setRenderEffect(null)

/** 同じく、決められた定数でない値を渡し、WrongConstant のエラーを作る。 */
internal fun ciBreakLintConstant(view: View) {
    view.visibility = 3
}
