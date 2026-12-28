// ⭐️ お気に入りの一覧の行き先（組4 の土台。画面はお気に入りの PR が書く）
package com.yoshidometoru.soramoyou.feature.favorites

import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.yoshidometoru.soramoyou.di.AppContainer
import kotlinx.serialization.Serializable

/** 「私のお気に入りの空」の一覧。 */
@Serializable
data object FavoritesRoute

/** お気に入りの一覧の行き先を、ログイン後のナビゲーションに足す。まだ画面が無く、開く入口も無い。 */
fun NavGraphBuilder.favoritesGraph(container: AppContainer, navController: NavHostController) {
    composable<FavoritesRoute> { }
}
