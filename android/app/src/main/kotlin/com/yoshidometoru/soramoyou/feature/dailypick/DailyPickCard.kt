// ⭐️ ホームの一覧の上に出す「今日のおすすめのそらもよう」のカード（iOS: Views/DailyPickCardView.swift）
package com.yoshidometoru.soramoyou.feature.dailypick

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.ui.component.ChevronRightIcon
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette

/**
 * 「今日のおすすめのそらもよう」のカード。写真は出さず、見出し・投稿者の名前・説明・「そらに出会う」を中央に出す
 * （空を見るかどうかは利用者に任せる。押すと投稿の詳細が開き、そこで写真が見える。iOS の利用者判断 2026-10-27 と同じ）。
 *
 * - [modifier] は、置く側のカードの面（ガラス）。根にそのまま付け、その後ろに押せる範囲と余白を付ける
 *   （面の切り抜きの後に押せる塊を置くので、波紋もカードの角丸で切れる）。ガラスの部品はこのファイルから参照しない。
 * - 文字の色は色の一式から読む（見出し・名前・説明は強調色、「そらに出会う」の帯は強調色の面に強調色の上の文字色）。
 *   iOS は常に明るい外観に固定するが、Android のカードの面はライトとダークで変わるので、色の一式がそれぞれのコントラストを保つ。
 * - 高さは固定しない。文字を大きくしても、見出しは折り返して全部出る。説明は iOS と同じく 2 行まで。
 * - 押せる所はカード全体の 1 つ。TalkBack には見出し・名前・説明を 1 つにまとめて読ませ、押すと何が起きるかを添える
 *   （「そらに出会う」の帯は、押せる所を 1 つにするための見せかけなので読まない。iOS の accessibilityLabel と同じ）。
 */
@Composable
internal fun DailyPickCard(item: DailyPickItem, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalSkyPalette.current
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clickable(onClickLabel = stringResource(R.string.daily_pick_hint), role = Role.Button, onClick = onClick)
            .padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        // 見出し（きらめき＋文字）。入りきらないときは折り返して全部出す
        Row(
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(imageVector = SparklesIcon, contentDescription = null, tint = palette.accent, modifier = Modifier.size(20.dp))
            Text(
                text = stringResource(R.string.daily_pick_title),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                color = palette.accent,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f, fill = false),
            )
        }

        // 投稿者のアイコンと名前。取れていないときは、灰色の丸と「ユーザー」（ホームの投稿者欄と同じ扱い）
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs),
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // アイコンは名前の横の飾りなので、TalkBack には読ませない（名前を読む）
                AsyncImage(
                    model = item.author?.photoUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .size(24.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                )
                Text(
                    text = item.authorName,
                    style = MaterialTheme.typography.titleSmall,
                    color = palette.accent,
                    textAlign = TextAlign.Center,
                    maxLines = NAME_MAX_LINES,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
            }
            item.caption?.let { caption ->
                Text(
                    text = caption,
                    style = MaterialTheme.typography.bodyMedium,
                    color = palette.accent,
                    textAlign = TextAlign.Center,
                    maxLines = CAPTION_MAX_LINES,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        // 「そらに出会う」。ボタンに見える形だけで、押せるのはカード全体（ボタンの中にボタンを入れない）。読み上げからは外す
        Row(
            modifier = Modifier
                .clearAndSetSemantics { }
                .background(palette.accent, CircleShape)
                .padding(horizontal = DesignTokens.Spacing.lg, vertical = DesignTokens.Spacing.sm),
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = stringResource(R.string.daily_pick_action),
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold,
                color = palette.onAccent,
            )
            Icon(imageVector = ChevronRightIcon, contentDescription = null, tint = palette.onAccent, modifier = Modifier.size(20.dp))
        }
    }
}

/** 名前の行数の上限。iOS は 1 行だが、文字を大きくしたときに切れないよう 2 行まで許す。 */
private const val NAME_MAX_LINES = 2

/** 説明の行数の上限（iOS の lineLimit(2) と同じ）。 */
private const val CAPTION_MAX_LINES = 2
