// ⭐️ ホームに差し込む「今日のおすすめのそらもよう」の口（組1。中身は組2。行き先は持たない）
package com.yoshidometoru.soramoyou.feature.dailypick

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.di.AppContainer

/**
 * ホームの「今日のおすすめのそらもよう」のカード（iOS: Views/DailyPickCardView.swift）。決まっているときだけ返す。
 *
 * 出すものが無ければ null を返し、置く側は場所も作らない（空の項目を一覧に足すと、読み上げの件数が変わる）。読み込みはこの関数の中で行う
 * （ホームの 1 枚が出ている間ずっと合成に入っているので、出すものが無くても動く）。
 * 返す中身が受け取る Modifier は、置く側のカードの面（ガラス）。ガラスの部品はこのファイルから参照できないので
 * （ScreenStyleSourceTest）、カードの根にそのまま付ける。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenPost 押したとき。その投稿の詳細を開く。
 */
@Composable
internal fun dailyPickHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenPost: (PostId) -> Unit,
): (@Composable (Modifier) -> Unit)? = null
