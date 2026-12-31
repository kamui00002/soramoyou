// ⭐️ ギャラリーの探索ヘッダー：並び替え・シャッフル・レイアウト切替・時間帯と空の種類の絞り込み・色で探す（iOS: Views/Components/GalleryExploreHeader.swift）
package com.yoshidometoru.soramoyou.feature.gallery

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.ui.component.ChoiceChip
import com.yoshidometoru.soramoyou.ui.component.ColorChoice
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.SkyColorPresets

/** 探索ヘッダーの 3 つの横に送れる行の位置。一覧と状態の表示の間で見出しが作り直されても、送った位置を保つために外で持つ。 */
internal class GalleryHeaderScrolls(val sort: ScrollState, val filter: ScrollState, val color: ScrollState)

@Composable
internal fun rememberGalleryHeaderScrolls(): GalleryHeaderScrolls =
    GalleryHeaderScrolls(rememberScrollState(), rememberScrollState(), rememberScrollState())

/** 並び替えチップの並び（iOS と同じ：新着・人気・週間・月間）。 */
private val SORT_CHIPS: List<Pair<GallerySortOrder, Int>> = listOf(
    GallerySortOrder.NEWEST to R.string.gallery_sort_newest,
    GallerySortOrder.POPULAR to R.string.gallery_sort_popular,
    GallerySortOrder.WEEKLY_RANKING to R.string.gallery_sort_weekly,
    GallerySortOrder.MONTHLY_RANKING to R.string.gallery_sort_monthly,
)

/** 押せないトグルのボタンを薄くする不透明度（iOS は 0.35。Material 3 の押せない表示と同じ程度）。 */
private const val DISABLED_ALPHA = 0.38f

/**
 * 探索ヘッダー。ランキングを出している間は、シャッフルとレイアウトの切替を押せなくする（順位そのものが内容で、専用の並びで出すため）。
 * 絞り込み中は、新着以外の並び替えチップを押せなくする（新着に固定）。色で探している間は、どの並び替えチップも選択中にしない。
 *
 * 選択中は色だけでなく、文字の太さと TalkBack の「選択中」でも伝える。押せる所は 48dp 以上（チップは Material 3 の最小の押せる大きさ）。
 */
@Composable
internal fun GalleryExploreHeader(
    state: GalleryUiState,
    actions: GalleryActions,
    scrolls: GalleryHeaderScrolls,
    modifier: Modifier = Modifier,
) {
    val selection = state.selection
    val ranking = selection.isRankingMode
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
        // 並び替え・シャッフル・レイアウト切替。チップは 4 つで狭い画面や文字を大きくした画面では収まらないので、横に送れる
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            Row(
                modifier = Modifier.weight(1f).horizontalScroll(scrolls.sort),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
            ) {
                SORT_CHIPS.forEach { (order, labelRes) ->
                    val disabled = order != GallerySortOrder.NEWEST && selection.hasActiveFilter
                    ChoiceChip(
                        label = stringResource(labelRes),
                        selected = !selection.isColorMode && selection.effectiveSortOrder == order && !disabled,
                        enabled = !disabled,
                        onClick = { actions.onSelectSort(order) },
                    )
                }
            }
            GalleryToggleButton(
                icon = GalleryShuffleIcon,
                description = stringResource(R.string.gallery_shuffle),
                isOn = state.isShuffled && !ranking,
                enabled = !ranking,
                onClick = actions.onToggleShuffle,
            )
            GalleryToggleButton(
                // 絵は、いまの並べ方を表す（iOS と同じ：モザイクのときは 2 段、グリッドのときは 2×2）
                icon = if (state.layoutMode == GalleryLayoutMode.MOSAIC) GalleryMosaicIcon else GalleryGridIcon,
                description = stringResource(R.string.gallery_layout_toggle),
                isOn = state.layoutMode == GalleryLayoutMode.MOSAIC && !ranking,
                enabled = !ranking,
                onClick = actions.onToggleLayout,
            )
        }

        // 絞り込み（時間帯 + 空の種類）
        Row(
            modifier = Modifier.horizontalScroll(scrolls.filter),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            TimeOfDay.entries.forEach { value ->
                ChoiceChip(
                    label = value.displayName,
                    selected = selection.timeOfDay == value,
                    onClick = { actions.onSelectTimeOfDay(value) },
                )
            }
            // 時間帯と空の種類の区切り（飾りなので読み上げない）
            VerticalDivider(modifier = Modifier.height(20.dp))
            SkyType.entries.forEach { value ->
                ChoiceChip(
                    label = value.displayName,
                    selected = selection.skyType == value,
                    onClick = { actions.onSelectSkyType(value) },
                )
            }
        }

        // 色で探す
        Row(
            modifier = Modifier.horizontalScroll(scrolls.color).selectableGroup(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            SkyColorPresets.forEach { preset ->
                ColorChoice(preset = preset, selected = selection.color == preset.hex, onClick = { actions.onSelectColor(preset.hex) })
            }
        }
    }
}

/**
 * シャッフル・レイアウトのトグルのボタン。入っているときは主色の丸、切れているときは面の色の丸。
 * 押せる大きさは IconOnlyButton（IconButton）の 48dp。入っているかは、色だけでなく TalkBack の「選択中」でも伝える。
 */
@Composable
private fun GalleryToggleButton(icon: ImageVector, description: String, isOn: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val container = if (isOn) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant
    val content = if (isOn) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant
    IconOnlyButton(
        imageVector = icon,
        contentDescription = description,
        onClick = onClick,
        modifier = Modifier
            .alpha(if (enabled) 1f else DISABLED_ALPHA)
            .background(container, CircleShape)
            .semantics { selected = isOn },
        enabled = enabled,
        tint = content,
    )
}
