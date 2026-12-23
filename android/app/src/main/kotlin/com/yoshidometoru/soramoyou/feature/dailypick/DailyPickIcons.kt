// ⭐️ 今日のおすすめのカードのアイコン（iOS の Label の icon「sparkles」にあたる形）
package com.yoshidometoru.soramoyou.feature.dailypick

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/*
 * Material Icons の AutoAwesome（塗り）と同じ形（24×24 の座標）。
 * アイコンの部品（material-icons-core）は依存に無いので、下のタブのアイコンと同じく、依存を足さずに形だけを書く。
 * 色は Icon が指定した色で塗り替える。
 */

/** 見出しの前に付ける、きらめきの印。 */
internal val SparklesIcon: ImageVector = pathIcon(
    "DailyPickSparkles",
    "M19,9l1.25,-2.75L23,5l-2.75,-1.25L19,1l-1.25,2.75L15,5l2.75,1.25L19,9z" +
        "M11.5,9.5L9,4L6.5,9.5L1,12l5.5,2.5L9,20l2.5,-5.5L17,12L11.5,9.5z" +
        "M19,15l-1.25,2.75L15,19l2.75,1.25L19,23l1.25,-2.75L23,19l-2.75,-1.25L19,15z",
)
