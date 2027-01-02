// ⭐️ 投稿情報の段の「空の種類」：自動判定の結果と、手での選び直し（Kiro android-sky-analysis タスク 7・要件 3・7）
package com.yoshidometoru.soramoyou.feature.compose

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.data.image.SkyAnalysisState
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/**
 * 見出し・判定の 1 行・5 つの選択肢・自動判定に戻すボタン（手で選んでいるときだけ押せる）。
 * 種類の名前は、ギャラリー・検索と同じ [SkyType.displayName]（strings.xml の `term_sky_type_*` と一致することは UiStringsTest が見る）。
 *
 * @param manual 手で選んだ種類（無ければ null） @param effective 投稿に保存する種類（手の選択、無ければ自動判定）
 */
@Composable
internal fun SkyTypeSection(
    analysis: SkyAnalysisState,
    manual: SkyType?,
    effective: SkyType?,
    enabled: Boolean,
    onSelect: (SkyType) -> Unit,
    onReset: () -> Unit,
) {
    Text(
        text = stringResource(R.string.compose_sky_type_label),
        style = MaterialTheme.typography.titleMedium,
        modifier = Modifier.semantics { heading() },
    )
    val detected = (analysis as? SkyAnalysisState.Done)?.analysis?.classification
    val status = when (analysis) {
        SkyAnalysisState.Idle -> null
        SkyAnalysisState.Running -> stringResource(R.string.compose_sky_type_running)
        is SkyAnalysisState.Done ->
            if (detected == null) {
                stringResource(R.string.compose_sky_type_failed)
            } else {
                stringResource(R.string.compose_sky_type_result, detected.type.displayName, detected.confidencePercent)
            }
    }
    // 判定中→結果・失敗の変化を読み上げに伝える（要件 7.1）
    if (status != null) {
        Text(
            text = status,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
    FlowRow(
        modifier = Modifier.selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        SkyType.entries.forEach { type ->
            ChoiceBox(label = type.displayName, selected = type == effective, enabled = enabled, onClick = { onSelect(type) })
        }
    }
    // 戻すボタンは、手で選んでいない間も消さずに使えない状態で残す。消すと、押した直後に TalkBack の位置が
    // 画面の先頭の「キャンセル」へ飛ぶため（AVD で実測。押す前に位置を移す書き方では直らなかった）
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        if (manual != null) {
            Text(text = stringResource(R.string.compose_sky_type_manual), style = MaterialTheme.typography.bodyMedium)
        }
        TextButton(onClick = onReset, enabled = enabled && manual != null) {
            Text(stringResource(if (detected == null) R.string.compose_sky_type_clear else R.string.compose_sky_type_reset))
        }
    }
}

/**
 * 選択肢 1 つ（気分の欄 [MoodSection] も使う）。選択中は太い枠・太字・✓（色だけに頼らない：要件 7.5）。1 つだけ選ぶ組なので、
 * ラジオボタンと選択中かを読ませる。もう一度押すと外れる組では、[role] をボタンにする。
 * 高さは固定せず最低 48dp にして、文字 200% でも欠けないようにする（要件 7.2・7.3）。
 */
@Composable
internal fun ChoiceBox(label: String, selected: Boolean, enabled: Boolean, role: Role = Role.RadioButton, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    val shape = MaterialTheme.shapes.small
    val color = if (enabled) scheme.onSurface else scheme.onSurfaceVariant
    val weight = if (selected) FontWeight.Bold else FontWeight.Normal
    Row(
        modifier = Modifier
            .defaultMinSize(minWidth = 48.dp, minHeight = 48.dp)
            .clip(shape)
            .border(if (selected) 2.dp else 1.dp, if (selected) scheme.primary else scheme.outline, shape)
            .selectable(selected = selected, enabled = enabled, role = role, onClick = onClick)
            .padding(horizontal = DesignTokens.Spacing.md, vertical = DesignTokens.Spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // 印は読ませない（選択中かは selectable が伝える）
        if (selected) Text(text = "✓", color = color, fontWeight = weight, modifier = Modifier.clearAndSetSemantics {})
        Text(text = label, style = MaterialTheme.typography.bodyLarge, color = color, fontWeight = weight)
    }
}
