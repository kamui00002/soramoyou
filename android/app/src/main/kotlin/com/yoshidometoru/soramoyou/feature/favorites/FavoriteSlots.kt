// ⭐️ お気に入りの差し込み口（組4 の土台。中身はお気に入りの PR が書く）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark

/** 🔖 を押した場所。[raw] は計測 `favorite_toggled` の `source` の値（iOS と同じ）。 */
enum class FavoriteSource(val raw: String) {
    HOME_CARD("home_card"),
    TAG_DETAIL("tag_detail"),
    POST_DETAIL("post_detail"),
}

/** カードと詳細に出す 🔖。出さないビルドでは null（置く側は、今の部品をそのまま出す）。まだ中身が無いので、いつも null。 */
@Composable
internal fun favoriteBookmark(container: AppContainer, source: FavoriteSource): PostBookmark? = null

/** 自分のプロフィールの「私のお気に入りの空」の入口。まだ中身が無いので、いつも null。 */
@Composable
internal fun favoritesProfileEntry(container: AppContainer, onOpen: () -> Unit): (@Composable (Modifier) -> Unit)? = null
