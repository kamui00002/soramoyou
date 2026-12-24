// ⭐️ 形（パスの文字列）からアイコンを作る補助と、複数の画面で使うアイコン
package com.yoshidometoru.soramoyou.ui.component

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * 24×24 の座標で書いた形 [pathData] から、塗りだけのアイコンを作る。アイコンの部品（material-icons）は依存に無いので、
 * 依存を足さずに形だけを書くために使う。塗りの黒は仮の色で、Icon が今の文字色（または渡した色）で塗り替える。
 */
internal fun pathIcon(name: String, pathData: String): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(pathData = addPathNodes(pathData), fill = SolidColor(Color.Black))
        .build()

/** 右向きの山形（iOS の `chevron.right`）。先へ進む印。 */
internal val ChevronRightIcon: ImageVector = pathIcon("ChevronRight", "M10,6L8.59,7.41 13.17,12l-4.58,4.59L10,18l6,-6z")
