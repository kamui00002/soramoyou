// ⭐️ ホームの「◯日連続」と「◯年前の今日の空」のカードの見た目、プロフィールの「空カレンダーを見る」（iOS: SkyStreakChipView・OnThisDayCardView・ProfileView.swift:439-459）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.ui.component.ChevronRightIcon
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens

/** カードの押せる高さの下限。 */
private val CARD_MIN_HEIGHT = 48.dp

/*
 * 3 つのカードの作り（どれも同じ）:
 * - 根は、置く側から受け取った Modifier（置く側のカードの面＝ガラス）を、そのまま使う。ガラスの部品はこのフォルダから参照できない
 *   （ScreenStyleSourceTest）ので、面を自分で描かない
 * - 押せる範囲は根の全体で、高さは 48dp 以上。高さと行数は固定せず、文字が増えれば伸びる
 * - TalkBack は、根の 1 文（iOS の accessibilityLabel と同じ文言）だけを読む。中の文字・アイコンは読ませない（二重に読まないため）
 */

/**
 * 連続日数のカード（iOS: SkyStreakChipView）。「🔥◯日連続」と、今日まだ投稿していなければ「今日も撮ろう」。
 * 押すと空カレンダーを開く（iOS は空図鑑。Android に図鑑は無い）。
 */
@Composable
internal fun StreakCard(streak: SkyStreakState, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val description = stringResource(R.string.streak_description, streak.currentStreak)
    Box(
        modifier = modifier
            .heightIn(min = CARD_MIN_HEIGHT)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
    ) {
        Row(
            modifier = Modifier
                .clearAndSetSemantics { }
                .padding(horizontal = DesignTokens.Spacing.md, vertical = DesignTokens.Spacing.sm)
                .align(Alignment.CenterStart),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(imageVector = FlameIcon, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(16.dp))
            Text(
                text = stringResource(R.string.streak_days, streak.currentStreak),
                style = MaterialTheme.typography.labelLarge,
            )
            // 今日まだ投稿していなければ、ひと押しの文言を添える
            if (!streak.didPostToday) {
                Text(
                    text = stringResource(R.string.streak_not_yet_today),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

/**
 * 「◯年前の今日の空」のカード（iOS: OnThisDayCardView）。いちばん新しい年の投稿を、写真・題・キャプション・「ほか N 件」で出す。
 * 押すとその投稿の詳細を開く（iOS は写真とキャプションだけの簡易な画面。Android は、通常の投稿詳細を開く）。
 */
@Composable
internal fun OnThisDayCard(memories: List<OnThisDayMemory>, onOpenPost: (PostId) -> Unit, modifier: Modifier = Modifier) {
    val memory = memories.firstOrNull() ?: return
    val description = stringResource(R.string.on_this_day_description, memory.yearsAgo)
    Box(
        modifier = modifier
            .heightIn(min = CARD_MIN_HEIGHT)
            .clickable(role = Role.Button) { onOpenPost(memory.post.postId) }
            .semantics { contentDescription = description },
    ) {
        Row(
            modifier = Modifier
                .clearAndSetSemantics { }
                .padding(DesignTokens.Spacing.md),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            AsyncImage(
                model = memory.post.coverImage.listUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(64.dp)
                    .clip(RoundedCornerShape(DesignTokens.Radius.md))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                    Icon(imageVector = HistoryIcon, contentDescription = null, modifier = Modifier.size(16.dp))
                    Text(
                        text = stringResource(R.string.on_this_day_title, memory.yearsAgo),
                        style = MaterialTheme.typography.titleSmall,
                    )
                }
                val caption = memory.post.caption
                if (!caption.isNullOrEmpty()) {
                    // 長い説明（最大 2000 文字）でホームの上のカードが伸びすぎないよう 2 行まで。全文は詳細で読める（iOS: OnThisDayCardView の lineLimit(2)）
                    Text(
                        text = caption,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (memories.size > 1) {
                    Text(
                        text = stringResource(R.string.on_this_day_more, memories.size - 1),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            Icon(imageVector = ChevronRightIcon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** 自分のプロフィールの「空カレンダーを見る」の入口（iOS: ProfileView.swift:439-459）。押すと空カレンダーを開く。 */
@Composable
internal fun SkyCalendarEntryCard(onClick: () -> Unit, modifier: Modifier = Modifier) {
    val label = stringResource(R.string.calendar_open)
    Box(
        modifier = modifier
            .heightIn(min = CARD_MIN_HEIGHT)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
    ) {
        Row(
            modifier = Modifier
                .clearAndSetSemantics { }
                .padding(DesignTokens.Spacing.md),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            Icon(imageVector = CalendarIcon, contentDescription = null)
            Text(text = label, style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
            Icon(imageVector = ChevronRightIcon, contentDescription = null)
        }
    }
}
