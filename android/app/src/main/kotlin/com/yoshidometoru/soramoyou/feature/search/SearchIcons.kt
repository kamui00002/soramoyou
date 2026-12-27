// ⭐️ 検索の画面で使うアイコン（入力を消す・検索）
package com.yoshidometoru.soramoyou.feature.search

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/*
 * Material Icons の Cancel（丸に×）・Search と同じ形（24×24 の座標）。アイコンの部品（material-icons-core）は依存に無いので、
 * 下のタブのアイコン（MainTabIcons）と同じく、依存を足さずに形だけを書く。色は Icon が今の文字色で塗り替える。
 * iOS の対応：xmark.circle.fill（SearchView.swift:129）・magnifyingglass（:268）。
 */

/** 丸の中に×。ハッシュタグの入力を消す。 */
internal val CancelIcon: ImageVector = pathIcon(
    "SearchCancel",
    "M12,2C6.47,2 2,6.47 2,12s4.47,10 10,10 10,-4.47 10,-10S17.53,2 12,2zM17,15.59L15.59,17 12,13.41 8.41,17 7,15.59 " +
        "10.59,12 7,8.41 8.41,7 12,10.59 15.59,7 17,8.41 13.41,12 17,15.59z",
)

/** 虫眼鏡。検索のボタン。 */
internal val SearchGlassIcon: ImageVector = pathIcon(
    "SearchGlass",
    "M15.5,14h-0.79l-0.28,-0.27C15.41,12.59 16,11.11 16,9.5 16,5.91 13.09,3 9.5,3S3,5.91 3,9.5 5.91,16 9.5,16" +
        "c1.61,0 3.09,-0.59 4.23,-1.57l0.27,0.28v0.79l5,4.99L20.49,19l-4.99,-5z" +
        "M9.5,14C7.01,14 5,11.99 5,9.5S7.01,5 9.5,5 14,7.01 14,9.5 11.99,14 9.5,14z",
)
