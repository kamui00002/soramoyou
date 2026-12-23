// ⭐️ 下のタブのアイコン（組1。iOS: Views/MainTabView.swift:64-82 の icon・selectedIcon にあたる形）
package com.yoshidometoru.soramoyou.feature.root

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/*
 * Material Icons の Home・PhotoLibrary・Add・Search・Person（塗りと線）と同じ形（24×24 の座標）。
 * アイコンの部品（material-icons-core）は依存に無いので、LikeButton のハートと同じく、依存を足さずに形だけを書く。
 * 色は Icon が今の文字色で塗り替える。
 */

/** タブ [tab] のアイコン。選んでいるときは塗り、そうでなければ線にする（検索と投稿は iOS と同じく 1 つの形だけ）。 */
internal fun mainTabIcon(tab: MainTab, selected: Boolean): ImageVector = when (tab) {
    MainTab.HOME -> if (selected) HomeFilled else HomeOutlined
    MainTab.GALLERY -> if (selected) PhotosFilled else PhotosOutlined
    MainTab.POST -> Plus
    MainTab.SEARCH -> Magnifier
    MainTab.PROFILE -> if (selected) PersonFilled else PersonOutlined
}

private val HomeFilled = tabIcon("TabHomeFilled", "M10,20v-6h4v6h5v-8h3L12,3 2,12h3v8z")

private val HomeOutlined = tabIcon(
    "TabHomeOutlined",
    "M12,5.69l5,4.5V18h-2v-6H9v6H7v-7.81l5,-4.5M12,3L2,12h3v8h6v-6h2v6h6v-8h3L12,3z",
)

private val PhotosFilled = tabIcon(
    "TabPhotosFilled",
    "M22,16V4c0,-1.1 -0.9,-2 -2,-2H8c-1.1,0 -2,0.9 -2,2v12c0,1.1 0.9,2 2,2h12c1.1,0 2,-0.9 2,-2z" +
        "M11,12l2.03,2.71L16,11l4,5H8l3,-4zM2,6v14c0,1.1 0.9,2 2,2h14v-2H4V6H2z",
)

private val PhotosOutlined = tabIcon(
    "TabPhotosOutlined",
    "M20,4v12H8V4h12m0,-2H8c-1.1,0 -2,0.9 -2,2v12c0,1.1 0.9,2 2,2h12c1.1,0 2,-0.9 2,-2V4c0,-1.1 -0.9,-2 -2,-2z" +
        "M11.5,11.67l1.69,2.26 2.48,-3.1L19,15H9zM2,6v14c0,1.1 0.9,2 2,2h14v-2H4V6H2z",
)

private val Plus = tabIcon("TabPlus", "M19,13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z")

private val Magnifier = tabIcon(
    "TabSearch",
    "M15.5,14h-0.79l-0.28,-0.27C15.41,12.59 16,11.11 16,9.5 16,5.91 13.09,3 9.5,3S3,5.91 3,9.5 5.91,16 9.5,16" +
        "c1.61,0 3.09,-0.59 4.23,-1.57l0.27,0.28v0.79l5,4.99L20.49,19l-4.99,-5z" +
        "M9.5,14C7.01,14 5,11.99 5,9.5S7.01,5 9.5,5 14,7.01 14,9.5 11.99,14 9.5,14z",
)

private val PersonFilled = tabIcon(
    "TabPersonFilled",
    "M12,12c2.21,0 4,-1.79 4,-4s-1.79,-4 -4,-4 -4,1.79 -4,4 1.79,4 4,4zM12,14c-2.67,0 -8,1.34 -8,4v2h16v-2" +
        "c0,-2.66 -5.33,-4 -8,-4z",
)

private val PersonOutlined = tabIcon(
    "TabPersonOutlined",
    "M12,5.9c1.16,0 2.1,0.94 2.1,2.1s-0.94,2.1 -2.1,2.1S9.9,9.16 9.9,8s0.94,-2.1 2.1,-2.1m0,9c2.97,0 6.1,1.46 6.1,2.1" +
        "v1.1L5.9,18.1L5.9,17c0,-0.64 3.13,-2.1 6.1,-2.1M12,4C9.79,4 8,5.79 8,8s1.79,4 4,4 4,-1.79 4,-4 -1.79,-4 -4,-4z" +
        "M12,13c-2.67,0 -8,1.34 -8,4v3h16v-3c0,-2.66 -5.33,-4 -8,-4z",
)

private fun tabIcon(name: String, pathData: String): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(pathData = addPathNodes(pathData), fill = SolidColor(Color.Black))
        .build()
