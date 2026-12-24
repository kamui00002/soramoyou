// ⭐️ ギャラリーの週間・月間ランキングの表示：1 位の大きなカード・2〜3 位の正方形カード・4 位以降の縦の行（iOS: Views/Components/RankingListView.swift）
package com.yoshidometoru.soramoyou.feature.gallery

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette
import com.yoshidometoru.soramoyou.ui.theme.MedalColors

/** ランキングの期間の言い方（「この1週間」「この30日間」）の文字列リソース。 */
@StringRes
internal fun rankingWindowRes(period: RankingPeriod): Int = when (period) {
    RankingPeriod.WEEKLY -> R.string.gallery_ranking_window_weekly
    RankingPeriod.MONTHLY -> R.string.gallery_ranking_window_monthly
}

/** 順位のメダルの色（色の一式の金・銀・銅）。1〜3 位以外は null。順位で決める：同数の 1 位が 2 件なら 2 件とも金。 */
@Composable
private fun medalColorsOf(rank: Int): MedalColors? {
    val medals = LocalSkyPalette.current.medals
    return when (RankMedal.of(rank)) {
        RankMedal.GOLD -> medals.gold
        RankMedal.SILVER -> medals.silver
        RankMedal.BRONZE -> medals.bronze
        null -> null
    }
}

/**
 * ランキングの集計方法の説明（一覧の先頭に出す。例「この1週間に集まったいいねの数で順位を付けています」）。
 * 横の余白は一覧（GalleryScreen の contentPadding）が持つので、ここでは付けない（付けると二重になり、カードの左端とそろわない）。
 */
@Composable
internal fun RankingCaption(period: RankingPeriod, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier.fillMaxWidth().padding(vertical = DesignTokens.Spacing.xs),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs),
    ) {
        Icon(imageVector = GalleryTrophyIcon, contentDescription = null, modifier = Modifier.size(16.dp))
        Text(
            text = stringResource(R.string.gallery_ranking_caption, stringResource(rankingWindowRes(period))),
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

/**
 * 1 件目の大きなカード（4:3。メダルの色の枠。1 位なら王冠つき）。横幅いっぱいに大きく出すので、写真は原寸を使い、
 * 読み込み中はサムネイルを先に見せる。
 * TalkBack には、中の文字を 1 つずつ読ませず「N位 名前 期間中のいいねn件」と 1 つにまとめて読ませる（iOS と同じ）。
 *
 * 名前・副題は maxLines = 1 + Ellipsis にする（2・3 位のカードと 4 位以降の行も同じ。iOS の lineLimit(1) と同じ）。
 * 他人の書いた長文（キャプションは 2000 文字まで入る）が、高さを 4:3・1:1 に固定したカードの中に入るので、
 * 「文字の行数を固定しない」決まりの例外にして、長文や文字 200% で写真が文字に隠れて切れないようにする。
 * 全文は詳細で読める。
 */
@Composable
internal fun RankingChampionCard(entry: RankedPost, author: AuthorDisplay?, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(DesignTokens.Radius.xl)
    val medal = medalColorsOf(entry.rank)
    // semantics の中では composable を呼べないので、先に読み上げの文を作る
    val description = rankingDescription(entry, author)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(CHAMPION_ASPECT_RATIO)
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .border(if (medal != null) 3.dp else 1.dp, medal?.container ?: MaterialTheme.colorScheme.outline, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
    ) {
        Box(modifier = Modifier.fillMaxSize().clearAndSetSemantics { }) {
            RankingPhoto(post = entry.post, full = true, modifier = Modifier.fillMaxSize())
            RankingBottomInfo(
                modifier = Modifier.align(Alignment.BottomCenter),
                topPadding = DesignTokens.Spacing.xl,
                horizontalPadding = DesignTokens.Spacing.md,
                bottomPadding = DesignTokens.Spacing.md,
            ) {
                AuthorAvatar(author, Modifier.size(32.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = rankingAuthorName(author),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = LocalSkyPalette.current.photoBadge.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    rankingSubtitle(emptyList(), entry.post.caption)?.let {
                        Text(
                            text = it,
                            style = MaterialTheme.typography.bodySmall,
                            color = LocalSkyPalette.current.photoBadge.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                RankingLikeLabel(count = entry.likeCount, style = MaterialTheme.typography.titleMedium, onPhoto = true)
            }
            // 王冠は「1 位」の印なので、rank が 1 のときだけ出す（削除・ブロックで先頭が 2 位になっても、王冠つきの金にしない）
            MedalBadge(
                rank = entry.rank,
                diameter = 56.dp,
                showsCrown = entry.rank == 1,
                modifier = Modifier.align(Alignment.TopStart).padding(DesignTokens.Spacing.md),
            )
        }
    }
}

/** 2・3 件目の正方形のカード（名前といいね数。サムネイルで足りる）。 */
@Composable
internal fun RankingRunnerUpCard(entry: RankedPost, author: AuthorDisplay?, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(DesignTokens.Radius.lg)
    val medal = medalColorsOf(entry.rank)
    // semantics の中では composable を呼べないので、先に読み上げの文を作る
    val description = rankingDescription(entry, author)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(1f)
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .border(if (medal != null) 2.dp else 1.dp, medal?.container ?: MaterialTheme.colorScheme.outline, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
    ) {
        Box(modifier = Modifier.fillMaxSize().clearAndSetSemantics { }) {
            RankingPhoto(post = entry.post, full = false, modifier = Modifier.fillMaxSize())
            RankingBottomInfo(
                modifier = Modifier.align(Alignment.BottomCenter),
                topPadding = DesignTokens.Spacing.lg,
                horizontalPadding = DesignTokens.Spacing.sm,
                bottomPadding = DesignTokens.Spacing.sm,
            ) {
                // カードの幅が狭いので、名前が残りの幅を使い、いいね数は常に見せる
                Text(
                    text = rankingAuthorName(author),
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.Bold,
                    color = LocalSkyPalette.current.photoBadge.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                RankingLikeLabel(count = entry.likeCount, style = MaterialTheme.typography.labelLarge, onPhoto = true)
            }
            MedalBadge(
                rank = entry.rank,
                diameter = 36.dp,
                showsCrown = false,
                modifier = Modifier.align(Alignment.TopStart).padding(DesignTokens.Spacing.sm),
            )
        }
    }
}

/** 4 件目以降の 1 行（順位の数字・サムネイル・投稿者・副題・いいね数）。 */
@Composable
internal fun RankingListRow(entry: RankedPost, author: AuthorDisplay?, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(DesignTokens.Radius.lg)
    // semantics の中では composable を呼べないので、先に読み上げの文を作る
    val description = rankingDescription(entry, author)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .border(1.dp, MaterialTheme.colorScheme.outline, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(DesignTokens.Spacing.sm).clearAndSetSemantics { },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            RowRank(rank = entry.rank)
            RankingPhoto(
                post = entry.post,
                full = false,
                modifier = Modifier.size(THUMBNAIL_SIZE).clip(RoundedCornerShape(DesignTokens.Radius.md)),
            )
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                Text(
                    text = rankingAuthorName(author),
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                rankingSubtitle(emptyList(), entry.post.caption)?.let {
                    Text(
                        text = it,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            // 右端の「♥ n」。写真の上でなく面の上なので、黒い下地の丸に白い文字で出す
            Surface(shape = CircleShape, color = LocalSkyPalette.current.photoBadge.scrim) {
                RankingLikeLabel(
                    count = entry.likeCount,
                    style = MaterialTheme.typography.labelLarge,
                    onPhoto = true,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }
    }
}

/**
 * 4 件目以降の行の順位の数字。同数で 3 位以内の投稿が 4 件目以降に来た場合（3 位が 3 件並ぶなど）は、メダルの色の丸に載せて、
 * 表彰台と同じ順位だと分かるようにする（iOS は数字そのものをメダルの色にするが、明るい面の上では読めないので、面のほうを塗る）。
 */
@Composable
private fun RowRank(rank: Int) {
    val medal = medalColorsOf(rank)
    val plate = if (medal != null) Modifier.clip(CircleShape).background(medal.container) else Modifier
    Box(
        modifier = Modifier.defaultMinSize(minWidth = RANK_COLUMN_WIDTH, minHeight = RANK_COLUMN_WIDTH).then(plate),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = rank.toString(),
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.ExtraBold,
            color = medal?.content ?: MaterialTheme.colorScheme.onSurface,
        )
    }
}

/** TalkBack の読み上げ（例「1位 そらさん 期間中のいいね17件」）。 */
@Composable
private fun rankingDescription(entry: RankedPost, author: AuthorDisplay?): String =
    stringResource(R.string.gallery_ranking_description, entry.rank, rankingAuthorName(author), entry.likeCount)

/**
 * ランキングの写真。[full] のときは原寸（横幅いっぱいのカード用）で、読み込み中はサムネイルを下に敷く。
 * それ以外はサムネイル（無ければ本体）。写真は飾りで、読み上げは親のカードがまとめる。
 */
@Composable
private fun RankingPhoto(post: PostView, full: Boolean, modifier: Modifier = Modifier) {
    Box(modifier = modifier.background(MaterialTheme.colorScheme.surfaceVariant)) {
        val cover = post.coverImage
        if (full && cover.thumbnail != null) {
            AsyncImage(model = cover.thumbnail, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        }
        AsyncImage(
            model = if (full) cover.url else cover.listUrl,
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

/** 投稿者のアイコン（丸。名前の横に出す飾りなので読み上げない）。無ければ面の色の丸。 */
@Composable
private fun AuthorAvatar(author: AuthorDisplay?, modifier: Modifier = Modifier) {
    AsyncImage(
        model = author?.photoUrl,
        contentDescription = null,
        contentScale = ContentScale.Crop,
        modifier = modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant),
    )
}

/**
 * 写真の下に敷く情報の行。写真の明るさによらず白い文字が読めるよう、透明から黒へのグラデーションを敷く。
 * 黒の濃さと文字の色は、色の一式の写真の札（photoBadge）から読む。
 */
@Composable
private fun RankingBottomInfo(
    modifier: Modifier,
    topPadding: Dp,
    horizontalPadding: Dp,
    bottomPadding: Dp,
    content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit,
) {
    val scrim = LocalSkyPalette.current.photoBadge.scrim
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, scrim)))
            .padding(start = horizontalPadding, end = horizontalPadding, top = topPadding, bottom = bottomPadding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        content = content,
    )
}

/** 「♥ n」（期間中に付いたいいね数。全期間の累計 likesCount ではない）。[onPhoto] なら写真・黒い下地の上なので白い文字にする。 */
@Composable
private fun RankingLikeLabel(count: Int, style: TextStyle, onPhoto: Boolean, modifier: Modifier = Modifier) {
    Row(modifier = modifier, verticalAlignment = Alignment.CenterVertically) {
        Icon(
            imageVector = GalleryHeartIcon,
            contentDescription = null,
            tint = DesignTokens.Colors.softPink,
            modifier = Modifier.size(16.dp),
        )
        Spacer(modifier = Modifier.width(DesignTokens.Spacing.xs))
        Text(
            text = count.toString(),
            style = style,
            fontWeight = FontWeight.ExtraBold,
            color = if (onPhoto) LocalSkyPalette.current.photoBadge.text else MaterialTheme.colorScheme.onSurface,
        )
    }
}

/**
 * 順位のメダル（丸の中に順位。1 位のカードでは王冠も入れる）。色は順位で決める。
 * 順位の数字が文字なので、文字サイズを大きくしても切れないよう、大きさは「最低でも [diameter]」にする。
 * 順位はカード全体の読み上げに入れているので、メダル単体は読ませない（親が中の意味を消している）。
 */
@Composable
private fun MedalBadge(rank: Int, diameter: Dp, showsCrown: Boolean, modifier: Modifier = Modifier) {
    val badge = LocalSkyPalette.current.photoBadge
    val medal = medalColorsOf(rank)
    val container = medal?.container ?: badge.scrim
    val content = medal?.content ?: badge.text
    Column(
        modifier = modifier
            .defaultMinSize(minWidth = diameter, minHeight = diameter)
            .clip(CircleShape)
            .background(container)
            .border(2.dp, badge.text, CircleShape)
            .padding(DesignTokens.Spacing.xs),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        if (showsCrown) {
            Icon(imageVector = GalleryCrownIcon, contentDescription = null, tint = content, modifier = Modifier.size(diameter * CROWN_RATIO))
        }
        Text(
            text = rank.toString(),
            style = if (showsCrown) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.ExtraBold,
            color = content,
        )
    }
}

/** 1 位のカードの縦横比（幅 : 高さ = 4 : 3。iOS: RankingChampionCard）。 */
private const val CHAMPION_ASPECT_RATIO = 4f / 3f

/** 4 件目以降の行のサムネイルの一辺（iOS: thumbnailSize）。 */
private val THUMBNAIL_SIZE = 72.dp

/** 順位の数字の列の最小幅と、メダルの丸の最小の大きさ（2 桁でも行ごとにサムネイルの位置がずれないよう、iOS: rankColumnWidth）。 */
private val RANK_COLUMN_WIDTH = 36.dp

/** メダルの直径に対する王冠の大きさ（iOS: diameter × 0.28 のフォントに相当）。 */
private const val CROWN_RATIO = 0.4f
