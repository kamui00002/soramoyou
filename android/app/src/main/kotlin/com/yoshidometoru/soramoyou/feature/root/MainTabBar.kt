// ⭐️ 画面の下端のタブ（ホーム・ギャラリー・投稿・検索・プロフィール）の見た目（組1。iOS: Views/MainTabView.swift:235-371）
package com.yoshidometoru.soramoyou.feature.root

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 画面の下端のタブ。いちばん外側の Scaffold の bottomBar の、バナー広告の下に置く（SoramoyouApp）。
 *
 * - 面は不透明（ガラスは使わない）。端末のナビゲーションバーの後ろまで面を広げ、中身だけをその上に置く
 * - 高さも名前の行数も固定しない。文字を大きくすると名前が折り返し、その分だけタブが高くなる（Material 3 の NavigationBar は使わず、
 *   自分で並べている。幅が 5 等分で狭く、文字 200% で「プロフィール」が 1 行に入らないため）
 * - 中央の投稿は丸い＋。iOS は 10pt 上へはみ出させるが、Android ではすぐ上の広告に重なるので、はみ出させない
 * - TalkBack は 5 つともタブとして読み、選んでいるかを伝える（selectable の役割 Tab。アイコンは名前と同じ意味なので読ませない）
 *
 * エミュレータで確かめたこと：タブの往復・横向き。⚠️ 未検証：実機・TalkBack・文字 200%。
 *
 * @param selected 選んでいるタブ。
 * @param showsPost 投稿のボタンを出すか（投稿の書き込みが無効なビルドでは出さない）。
 * @param onPress タブを押した。
 */
@Composable
internal fun MainTabBar(selected: MainTab, showsPost: Boolean, onPress: (MainTab) -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(DesignTokens.Spacing.xs)
                .selectableGroup(),
            verticalAlignment = Alignment.Top,
        ) {
            MainTab.entries.filter { it != MainTab.POST || showsPost }.forEach { tab ->
                MainTabItem(tab = tab, selected = tab == selected, onClick = { onPress(tab) }, modifier = Modifier.weight(1f))
            }
        }
    }
}

/** タブ 1 つ（アイコンの下に名前）。押せる範囲は 1 つの列の全体で、最低 48dp の高さを保つ。 */
@Composable
private fun MainTabItem(tab: MainTab, selected: Boolean, onClick: () -> Unit, modifier: Modifier) {
    val colors = MaterialTheme.colorScheme
    // アイコンの丸い地の色と、アイコンの色。投稿はいつも主色の丸、選んでいるタブは控えめな丸、ほかは地なし
    val (circle, iconColor) = when {
        tab == MainTab.POST -> colors.primary to colors.onPrimary
        selected -> colors.secondaryContainer to colors.onSecondaryContainer
        else -> Color.Transparent to colors.onSurfaceVariant
    }
    Column(
        modifier = modifier
            .heightIn(min = 48.dp)
            .selectable(selected = selected, role = Role.Tab, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Box(modifier = Modifier.background(circle, CircleShape).padding(DesignTokens.Spacing.xs)) {
            Icon(imageVector = mainTabIcon(tab, selected), contentDescription = null, tint = iconColor)
        }
        Text(
            text = stringResource(tab.labelRes),
            style = MaterialTheme.typography.labelSmall,
            color = if (selected) colors.primary else colors.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
    }
}
