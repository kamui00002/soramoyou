// ⭐️ 「反応してくれた人」の差し込み口：自分のプロフィールの入口（android-reacted-users 条件 1）
package com.yoshidometoru.soramoyou.feature.reaction

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.calendar.ProfileEntryCard
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/** 自分のプロフィールの「反応してくれた人を見る」の入口（iOS: Views/ProfileView.swift）。読むだけの画面なので、どのビルドでも出す。 */
internal fun reactedUsersProfileEntry(onOpen: () -> Unit): @Composable (Modifier) -> Unit =
    { modifier -> ProfileEntryCard(icon = ReactionIcon, label = stringResource(R.string.reacted_users_open), onClick = onOpen, modifier = modifier) }

/** 四角い枠の中のハート（iOS の `heart.text.square` にあたる）。枠は Material Icons の枠、ハートは LikeButton と同じ形を小さくしたもの。 */
private val ReactionIcon: ImageVector = pathIcon(
    "Reaction",
    "M19,3H5c-1.1,0 -2,0.9 -2,2v14c0,1.1 0.9,2 2,2h14c1.1,0 2,-0.9 2,-2V5c0,-1.1 -0.9,-2 -2,-2zM19,19H5V5h14v14z" +
        "M12,15.67l-0.58,-0.53C9.36,13.27 8,12.04 8,10.53 8,9.3 8.97,8.33 10.2,8.33c0.7,0 1.36,0.32 1.8,0.84" +
        "C12.44,8.65 13.1,8.33 13.8,8.33 15.03,8.33 16,9.3 16,10.53c0,1.51 -1.36,2.74 -3.42,4.61L12,15.67z",
)
