// ⭐️ 「反応してくれた人」の行き先（組4 の土台。画面は反応の PR が書く）
package com.yoshidometoru.soramoyou.feature.reaction

import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.yoshidometoru.soramoyou.di.AppContainer
import kotlinx.serialization.Serializable

/** 「反応してくれた人」の一覧。 */
@Serializable
data object ReactedUsersRoute

/** 「反応してくれた人」の行き先を、ログイン後のナビゲーションに足す。まだ画面が無く、開く入口も無い。 */
fun NavGraphBuilder.reactionGraph(container: AppContainer, navController: NavHostController) {
    composable<ReactedUsersRoute> { }
}
