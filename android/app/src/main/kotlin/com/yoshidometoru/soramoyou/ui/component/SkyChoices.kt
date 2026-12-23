// ⭐️ 空の写真を探す条件の選択肢：文字のチップと、色の丸（ギャラリーと検索で同じ見た目と読み上げにする。iOS: SearchView.swift の FilterChip・ColorSelectionButton）
package com.yoshidometoru.soramoyou.ui.component

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.SkyColorPreset

/**
 * 並び替え・時間帯・空の種類のチップ。選択中は主色で塗り、文字を太くする（色だけに頼らない。TalkBack の選択中は FilterChip が伝える）。
 * 押せないときは、Material 3 の押せない表示（薄く）になる。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChoiceChip(label: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        label = { Text(text = label, fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal) },
        modifier = modifier,
        enabled = enabled,
        colors = FilterChipDefaults.filterChipColors(
            selectedContainerColor = MaterialTheme.colorScheme.primary,
            selectedLabelColor = MaterialTheme.colorScheme.onPrimary,
        ),
    )
}

/**
 * 色の選択肢 1 つ（色の丸と名前）。選択中は丸の縁を太くし、名前を太くする。並べる側に selectableGroup を付けて使う。
 * TalkBack には、名前と選択中をラジオボタンとして読ませる（名前の文字がそのまま説明になる）。押せる大きさは 48dp 以上で、名前は折り返す。
 */
@Composable
fun ColorChoice(preset: SkyColorPreset, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    Column(
        modifier = modifier
            .defaultMinSize(minWidth = 48.dp, minHeight = 48.dp)
            .clip(MaterialTheme.shapes.small)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(DesignTokens.Spacing.xs),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // 中身の無い丸なので、最小の大きさがそのまま大きさになる
        Box(
            modifier = Modifier
                .defaultMinSize(minWidth = 40.dp, minHeight = 40.dp)
                .clip(CircleShape)
                .background(preset.color)
                .border(
                    width = if (selected) 3.dp else 1.dp,
                    color = if (selected) scheme.onSurface else scheme.outline,
                    shape = CircleShape,
                ),
        )
        Text(
            text = stringResource(preset.nameRes),
            style = MaterialTheme.typography.labelSmall,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
            textAlign = TextAlign.Center,
        )
    }
}
