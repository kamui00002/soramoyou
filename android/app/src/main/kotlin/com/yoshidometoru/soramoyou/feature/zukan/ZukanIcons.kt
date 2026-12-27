// ⭐️ 空図鑑で使うアイコン（iOS の SF Symbols にあたる形）
package com.yoshidometoru.soramoyou.feature.zukan

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/*
 * 作り方は CalendarIcons と同じ（24×24 の座標で形だけを書き、色は Icon が塗り替える）。どれも飾りで、意味は隣の文字か読み上げが持つ。
 */

/** iOS の `books.vertical.fill`（プロフィールの入口）。しおりの付いた本 1 冊で描く。 */
internal val BookIcon: ImageVector = pathIcon(
    "Book",
    "M18,2H6c-1.1,0 -2,0.9 -2,2v16c0,1.1 0.9,2 2,2h12c1.1,0 2,-0.9 2,-2V4c0,-1.1 -0.9,-2 -2,-2z" +
        "M6,4h5v8l-2.5,-1.5L6,12V4z",
)

/** iOS の `sunset.fill`・`sunrise.fill`。太陽だけで描く。 */
internal val SunIcon: ImageVector = pathIcon(
    "Sun",
    "M6.76,4.84l-1.8,-1.79 -1.41,1.41 1.79,1.79 1.42,-1.41z" +
        "M4,10.5L1,10.5v2h3v-2z" +
        "M13,0.55h-2L11,3.5h2L13,0.55z" +
        "M20.45,4.46l-1.41,-1.41 -1.79,1.79 1.41,1.41 1.79,-1.79z" +
        "M17.24,18.16l1.79,1.8 1.41,-1.41 -1.8,-1.79 -1.4,1.4z" +
        "M20,10.5v2h3v-2h-3z" +
        "M12,5.5c-3.31,0 -6,2.69 -6,6s2.69,6 6,6 6,-2.69 6,-6 -2.69,-6 -6,-6z" +
        "M11,22.45h2L13,19.5h-2v2.95z" +
        "M3.55,18.54l1.41,1.41 1.79,-1.8 -1.41,-1.41 -1.79,1.8z",
)

/** iOS の `clock.fill`。 */
internal val ClockIcon: ImageVector = pathIcon(
    "Clock",
    "M11.99,2C6.47,2 2,6.48 2,12s4.47,10 9.99,10C17.52,22 22,17.52 22,12S17.52,2 11.99,2z" +
        "M12,20c-4.42,0 -8,-3.58 -8,-8s3.58,-8 8,-8 8,3.58 8,8 -3.58,8 -8,8z" +
        "M12.5,7H11v6l5.25,3.15 0.75,-1.23 -4.5,-2.67z",
)

/** iOS の `leaf.fill`。 */
internal val LeafIcon: ImageVector = pathIcon(
    "Leaf",
    "M6.05,8.05c-2.73,2.73 -2.73,7.15 -0.02,9.88 1.47,-3.4 4.09,-6.24 7.36,-7.93 -2.77,2.34 -4.71,5.61 -5.39,9.32 " +
        "2.6,1.23 5.8,0.78 7.95,-1.37C19.43,14.47 20,4 20,4S9.53,4.57 6.05,8.05z",
)

/** 集めたマスの印。 */
internal val CheckIcon: ImageVector = pathIcon("Check", "M9,16.17L4.83,12l-1.42,1.41L9,19 21,7l-1.41,-1.41z")
