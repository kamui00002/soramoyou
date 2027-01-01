// ⭐️ 「反応してくれた人」の差し込み口（組4 の土台。中身は反応の PR が書く）
package com.yoshidometoru.soramoyou.feature.reaction

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.di.AppContainer

/** 自分のプロフィールの「反応してくれた人を見る」の入口。まだ中身が無いので、いつも null。 */
@Composable
internal fun reactedUsersProfileEntry(container: AppContainer, onOpen: () -> Unit): (@Composable (Modifier) -> Unit)? = null
