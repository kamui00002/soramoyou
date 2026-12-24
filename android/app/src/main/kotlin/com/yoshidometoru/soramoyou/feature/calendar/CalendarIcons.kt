// ⭐️ 空カレンダーとホームのカードで使うアイコン（iOS の SF Symbols にあたる形）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/*
 * アイコンの部品（material-icons）は依存に無いので、MainTabIcons・LikeButton と同じく、依存を足さずに形だけを 24×24 の座標で書く。
 * 色は Icon が今の文字色（または渡した色）で塗り替える。どれも飾りで、意味は隣の文字が持つ。
 */

/** iOS の `calendar`。 */
internal val CalendarIcon: ImageVector = pathIcon(
    "CalendarToday",
    "M20,3h-1L19,1h-2v2L7,3L7,1L5,1v2L4,3c-1.1,0 -2,0.9 -2,2v16c0,1.1 0.9,2 2,2h16c1.1,0 2,-0.9 2,-2L22,5c0,-1.1 -0.9,-2 -2,-2z" +
        "M20,21L4,21L4,8h16v13z",
)

/** iOS の `flame.fill`（炎の形を、しずくに切れ込みを入れて描いたもの）。 */
internal val FlameIcon: ImageVector = pathIcon(
    "Flame",
    "M12,2C12,2 5,8.5 5,14.5C5,18.4 8.1,22 12,22C15.9,22 19,18.4 19,14.5C19,11.8 17.6,9.8 16,8.2" +
        "C15.8,10 15,11.2 14,12C14,8 12,2 12,2z",
)

/** iOS の `clock.arrow.circlepath`（時計と戻る矢印）。 */
internal val HistoryIcon: ImageVector = pathIcon(
    "History",
    "M13,3c-4.97,0 -9,4.03 -9,9L1,12l3.89,3.89 0.07,0.14L9,12L6,12c0,-3.87 3.13,-7 7,-7s7,3.13 7,7 -3.13,7 -7,7" +
        "c-1.93,0 -3.68,-0.79 -4.94,-2.06l-1.42,1.42C8.27,19.99 10.51,21 13,21c4.97,0 9,-4.03 9,-9s-4.03,-9 -9,-9z" +
        "M12,8v5l4.28,2.54 0.72,-1.21 -3.5,-2.08L13.5,8L12,8z",
)

/** iOS の `chevron.left`。 */
internal val ChevronLeftIcon: ImageVector = pathIcon("ChevronLeft", "M15.41,7.41L14,6l-6,6 6,6 1.41,-1.41L10.83,12z")

/** iOS の `square.stack.fill`（同じ日に複数の投稿があるしるし）。 */
internal val StackIcon: ImageVector = pathIcon(
    "Layers",
    "M11.99,18.54l-7.37,-5.73L3,14.07l9,7 9,-7 -1.63,-1.27 -7.38,5.74zM12,16l7.36,-5.73L21,9l-9,-7 -9,7 1.63,1.27L12,16z",
)

/** iOS の `cloud.sun`（月が空のときの表示）。雲だけで描く。 */
internal val CloudIcon: ImageVector = pathIcon(
    "Cloud",
    "M19.35,10.04C18.67,6.59 15.64,4 12,4 9.11,4 6.6,5.64 5.35,8.04 2.34,8.36 0,10.91 0,14c0,3.31 2.69,6 6,6h13" +
        "c2.76,0 5,-2.24 5,-5 0,-2.64 -2.05,-4.78 -4.65,-4.96z",
)
