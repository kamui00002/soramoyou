// ⭐️ 🔖 のボタン（android-favorites 要件 1.14・2.7・8.4・8.5・8.8）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/**
 * 🔖 のボタン。保存済みかは、色でなく形（塗りつぶしと輪郭）で示す。件数は出さない。
 * 通信中も薄くしない（押下は [com.yoshidometoru.soramoyou.data.repository.FavoriteStateStore] が無視する。薄くすると、押すたびにちらつく）。
 */
@Composable
internal fun FavoriteButton(isSaved: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val look = favoriteButtonLookOf(isSaved)
    IconOnlyButton(imageVector = look.icon, contentDescription = stringResource(look.action), onClick = onClick, modifier = modifier)
}

/** @property action 読み上げる文。押すと起こることを言う。 */
internal data class FavoriteButtonLook(val icon: ImageVector, @param:StringRes val action: Int)

internal fun favoriteButtonLookOf(isSaved: Boolean): FavoriteButtonLook =
    if (isSaved) {
        FavoriteButtonLook(BookmarkFilled, R.string.favorites_action_remove)
    } else {
        FavoriteButtonLook(BookmarkOutlined, R.string.favorites_action_add)
    }

/** しおりのアイコン 2 つ。Material Icons の Bookmark・BookmarkBorder と同じ形。 */
internal val BookmarkFilled: ImageVector =
    pathIcon("Bookmark", "M17,3H7c-1.1,0 -1.99,0.9 -1.99,2L5,21l7,-3 7,3V5c0,-1.1 -0.9,-2 -2,-2z")

internal val BookmarkOutlined: ImageVector = pathIcon(
    "BookmarkBorder",
    "M17,3H7c-1.1,0 -1.99,0.9 -1.99,2L5,21l7,-3 7,3V5c0,-1.1 -0.9,-2 -2,-2zM17,18l-5,-2.18L7,18V5h10v13z",
)
