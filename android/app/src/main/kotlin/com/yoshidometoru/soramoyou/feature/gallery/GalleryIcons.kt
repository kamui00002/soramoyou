// ⭐️ ギャラリーのアイコン（シャッフル・グリッド・モザイク・トロフィー・王冠・ハート）
package com.yoshidometoru.soramoyou.feature.gallery

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/*
 * Material Icons の Shuffle・GridView・ViewAgenda・EmojiEvents（トロフィー）・Favorite と同じ形（24×24 の座標）。
 * アイコンの部品（material-icons-core）は依存に無いので、LikeButton のハートと同じく、依存を足さずに形だけを書く。
 * 色は Icon が今の文字色（または渡した色）で塗り替える。iOS の SF Symbols（shuffle・square.grid.2x2・rectangle.grid.1x2・trophy.fill・
 * crown.fill・heart.fill）にあたる。
 */

/** シャッフル（iOS: shuffle）。 */
internal val GalleryShuffleIcon: ImageVector = pathIcon(
    "GalleryShuffle",
    "M10.59,9.17L5.41,4 4,5.41l5.17,5.17 1.42,-1.41zM14.5,4l2.04,2.04L4,18.59 5.41,20 17.96,7.46 20,9.5L20,4h-5.5z" +
        "M14.83,13.41l-1.41,1.41 3.13,3.13L14.5,20L20,20v-5.5l-2.04,2.04 -3.13,-3.13z",
)

/** 正方形グリッド（iOS: square.grid.2x2）。いまがグリッドのときの、レイアウト切替ボタンの絵に使う。 */
internal val GalleryGridIcon: ImageVector = pathIcon(
    "GalleryGrid",
    "M3,3v8h8L11,3L3,3zM9,9L5,9L5,5h4v4zM3,13v8h8v-8L3,13zM9,19L5,19v-4h4v4zM13,3v8h8L21,3h-8zM19,9h-4L15,5h4v4z" +
        "M13,13v8h8v-8h-8zM19,19h-4v-4h4v4z",
)

/** 横長の 2 段（iOS: rectangle.grid.1x2）。いまがモザイクのときの、レイアウト切替ボタンの絵に使う。 */
internal val GalleryMosaicIcon: ImageVector = pathIcon(
    "GalleryMosaic",
    "M20,13H3c-0.55,0 -1,0.45 -1,1v6c0,0.55 0.45,1 1,1h17c0.55,0 1,-0.45 1,-1v-6c0,-0.55 -0.45,-1 -1,-1z" +
        "M20,3H3c-0.55,0 -1,0.45 -1,1v6c0,0.55 0.45,1 1,1h17c0.55,0 1,-0.45 1,-1V4c0,-0.55 -0.45,-1 -1,-1z",
)

/** トロフィー（iOS: trophy.fill）。ランキングの説明の頭に付ける。 */
internal val GalleryTrophyIcon: ImageVector = pathIcon(
    "GalleryTrophy",
    "M19,5h-2L17,3L7,3v2L5,5c-1.1,0 -2,0.9 -2,2v1c0,2.55 1.92,4.63 4.39,4.94 0.63,1.5 1.98,2.63 3.61,2.96L12,19L7,19v2h10v-2h-5" +
        "v-3.1c1.63,-0.33 2.98,-1.46 3.61,-2.96C19.08,12.63 21,10.55 21,8L21,7c0,-1.1 -0.9,-2 -2,-2zM5,8L5,7h2v3.82C5.84,10.4 5,9.3 5,8z" +
        "M19,8c0,1.3 -0.84,2.4 -2,2.82L17,7h2v1z",
)

/** 王冠（iOS: crown.fill）。1 位のカードのメダルに入れる。 */
internal val GalleryCrownIcon: ImageVector = pathIcon(
    "GalleryCrown",
    "M5,16L3,5l5.5,5L12,2l3.5,8L21,5l-2,11H5zM19,19c0,0.6 -0.4,1 -1,1H6c-0.6,0 -1,-0.4 -1,-1v-1h14v1z",
)

/** 塗りのハート（iOS: heart.fill）。期間中のいいね数の頭に付ける。LikeButton のハートと同じ形。 */
internal val GalleryHeartIcon: ImageVector = pathIcon(
    "GalleryHeart",
    "M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09" +
        "C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z",
)
