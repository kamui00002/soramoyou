// ⭐️ 空図鑑の画面：案内・集めた数・連続記録と月の表・空 × 時間帯の表・バッジ（iOS: Views/SkyZukanView.swift・SkyStreakCalendarView.swift・Components/SkyBadgeView.swift）
package com.yoshidometoru.soramoyou.feature.zukan

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.feature.calendar.CloudIcon
import com.yoshidometoru.soramoyou.feature.calendar.FlameIcon
import com.yoshidometoru.soramoyou.feature.calendar.MonthGrid
import com.yoshidometoru.soramoyou.feature.calendar.MonthTable
import com.yoshidometoru.soramoyou.feature.calendar.SkyStreakState
import com.yoshidometoru.soramoyou.feature.calendar.StackIcon
import com.yoshidometoru.soramoyou.feature.dailypick.SparklesIcon
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import java.time.LocalDate
import java.time.YearMonth

/** 中身の幅の上限（空カレンダーと同じ）。 */
private val CONTENT_MAX_WIDTH = 560.dp

/** 月の表の日の丸の大きさの上限。画面が広いときに丸だけが大きくならないようにする。 */
private val DAY_MAX_SIZE = 44.dp

/** 空 × 時間帯の表で、空の種類の列が、時間帯の列の何倍の幅を取るか。 */
private const val SKY_TYPE_COLUMN_WEIGHT = 1.3f

/**
 * 自分の空図鑑の画面。読み込みは ViewModel が 1 回だけ行い、失敗は空カレンダーと同じ再試行の画面で出す（iOS は警告の表示）。
 *
 * iOS とわざと変えた所：都道府県と「全国の空」・天名の紹介は出さない／面は空カレンダーと同じ無地／バッジは 1 行に 1 つで、取り方の説明も出す
 * （iOS は格子に名前だけ。説明が長く、文字を大きくすると格子に収まらない）／集めたマスは空のアイコンでなくチェックの印。
 */
@Composable
fun SkyZukanScreen(
    state: SkyZukanUiState,
    isOnline: Boolean,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier = modifier.fillMaxSize()) {
        TextButton(onClick = onBack, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm)) {
            Text(stringResource(R.string.action_back))
        }
        Text(
            text = stringResource(R.string.zukan_title),
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier
                .padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm)
                .semantics { heading() },
        )
        when (zukanContentOf(state)) {
            ZukanContent.LOADING -> LoadingContent()
            ZukanContent.ERROR -> ErrorContent(
                onRetry = onRetry,
                message = stringResource(feedErrorMessageRes(requireNotNull(state.error))),
            )
            ZukanContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = onRetry)
            ZukanContent.EMPTY -> ZukanSections {
                IntroCard()
                EmptyCard()
            }
            ZukanContent.COLLECTION -> ZukanSections {
                IntroCard()
                SummaryCard(state.collection)
                StreakSection(state.streak, state.today)
                MatrixCard(state.collection)
                BadgesCard(state.collection)
            }
        }
    }
}

/** カードを縦に並べて送れるようにする。 */
@Composable
private fun ZukanSections(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = DesignTokens.Spacing.sm),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = CONTENT_MAX_WIDTH)
                .fillMaxWidth()
                .padding(bottom = DesignTokens.Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
            content = content,
        )
    }
}

/** カードの面（空カレンダーと同じ無地の Surface）。 */
@Composable
private fun ZukanCard(
    modifier: Modifier = Modifier,
    horizontalAlignment: Alignment.Horizontal = Alignment.Start,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(DesignTokens.Radius.xl),
        color = MaterialTheme.colorScheme.surface,
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(DesignTokens.Spacing.md),
            horizontalAlignment = horizontalAlignment,
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
            content = content,
        )
    }
}

/** 使い方の案内（iOS: introSection）。 */
@Composable
private fun IntroCard() {
    ZukanCard {
        Row(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            Icon(imageVector = SparklesIcon, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
            Column(verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                Text(text = stringResource(R.string.zukan_intro_title), style = MaterialTheme.typography.titleSmall)
                SupportText(stringResource(R.string.zukan_intro_message))
            }
        }
    }
}

/** 投稿が 0 件のときの案内（iOS: emptySection）。 */
@Composable
private fun EmptyCard() {
    ZukanCard(horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(
            imageVector = CloudIcon,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(40.dp),
        )
        Text(text = stringResource(R.string.zukan_empty_title), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        SupportText(stringResource(R.string.zukan_empty_message), textAlign = TextAlign.Center)
    }
}

/** 集めた枚数と、種類・時間帯・季節の達成数（iOS: summarySection）。 */
@Composable
private fun SummaryCard(collection: SkyCollection) {
    ZukanCard(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            text = stringResource(R.string.zukan_total, collection.totalPosts),
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
        )
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            val stat = Modifier.weight(1f)
            SummaryStat(R.string.zukan_stat_sky_types, collection.skyTypes.size, SkyType.entries.size, stat)
            SummaryStat(R.string.zukan_stat_times, collection.timesOfDay.size, TimeOfDay.entries.size, stat)
            SummaryStat(R.string.zukan_stat_seasons, collection.seasons.size, Season.entries.size, stat)
        }
    }
}

/** 達成数 1 つ。数と名前を 1 つにまとめて読ませる。 */
@Composable
private fun SummaryStat(titleRes: Int, current: Int, total: Int, modifier: Modifier = Modifier) {
    Column(modifier = modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            text = stringResource(R.string.zukan_progress, current, total),
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
        )
        SupportText(stringResource(titleRes), textAlign = TextAlign.Center)
    }
}

/** 連続記録と月の表（iOS: streakSection）。表示中の月は rememberSaveable で持つ（回転・タブの行き来で残る）。 */
@Composable
private fun StreakSection(streak: SkyStreakState, today: LocalDate) {
    val currentIndex = MonthGrid.indexOf(YearMonth.from(today))
    var monthIndex by rememberSaveable { mutableStateOf(currentIndex) }
    val displayed = MonthGrid.monthOfIndex(monthIndex.coerceAtMost(currentIndex))
    ZukanCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            Icon(imageVector = FlameIcon, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = if (streak.currentStreak > 0) {
                        stringResource(R.string.streak_days, streak.currentStreak)
                    } else {
                        stringResource(R.string.zukan_streak_none_title)
                    },
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                )
                SupportText(
                    stringResource(
                        when {
                            streak.currentStreak == 0 -> R.string.zukan_streak_none_message
                            streak.didPostToday -> R.string.zukan_streak_posted_today
                            else -> R.string.zukan_streak_not_yet_today
                        },
                    ),
                )
            }
            if (streak.longestStreak > 0) {
                Column(modifier = Modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(
                        text = stringResource(R.string.calendar_cell_day, streak.longestStreak),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                    )
                    SupportText(stringResource(R.string.zukan_streak_longest))
                }
            }
        }
        HorizontalDivider()
        MonthTable(
            displayed = displayed,
            today = today,
            onPreviousMonth = { monthIndex = MonthGrid.indexOf(displayed) - 1 },
            onNextMonth = { monthIndex = MonthGrid.indexOf(displayed) + 1 },
        ) { date, cellModifier ->
            StreakDay(day = date.dayOfMonth, posted = date in streak.postedDays, isToday = date == today, modifier = cellModifier)
        }
    }
}

/**
 * 月の表の日 1 つ。投稿した日は塗りつぶした丸と太字、今日は輪（iOS: SkyStreakCalendarView の dayCell）。押せない。
 * 読み上げは「◯日、今日、投稿あり」。
 */
@Composable
private fun StreakDay(day: Int, posted: Boolean, isToday: Boolean, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    val label = stringResource(R.string.calendar_cell_day, day) +
        (if (isToday) stringResource(R.string.calendar_cell_today) else "") +
        (if (posted) stringResource(R.string.zukan_day_posted) else "")
    Box(
        modifier = modifier
            .clearAndSetSemantics { contentDescription = label }
            .padding(2.dp),
        contentAlignment = Alignment.Center,
    ) {
        var face = Modifier.widthIn(max = DAY_MAX_SIZE).fillMaxWidth().aspectRatio(1f)
        if (posted) face = face.background(scheme.primary, CircleShape)
        if (isToday) face = face.border(2.dp, scheme.onSurface, CircleShape)
        Box(modifier = face, contentAlignment = Alignment.Center) {
            Text(
                text = day.toString(),
                style = MaterialTheme.typography.labelSmall,
                fontWeight = if (posted) FontWeight.Bold else FontWeight.Normal,
                color = if (posted) scheme.onPrimary else scheme.onSurfaceVariant,
            )
        }
    }
}

/** 空の種類 5 × 時間帯 4 の表（iOS: matrixSection）。 */
@Composable
private fun MatrixCard(collection: SkyCollection) {
    ZukanCard {
        SectionTitle(R.string.zukan_matrix_title, R.string.zukan_matrix_legend)
        // 見出しの行と列は読ませない（マスの読み上げに、種類と時間帯の名前が入っている）
        Row(modifier = Modifier.clearAndSetSemantics { }, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
            Box(modifier = Modifier.weight(SKY_TYPE_COLUMN_WEIGHT))
            TimeOfDay.entries.forEach { time ->
                Text(
                    text = time.displayName,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.weight(1f),
                )
            }
        }
        SkyType.entries.forEach { sky ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                Text(
                    text = sky.displayName,
                    style = MaterialTheme.typography.labelSmall,
                    modifier = Modifier
                        .weight(SKY_TYPE_COLUMN_WEIGHT)
                        .clearAndSetSemantics { },
                )
                TimeOfDay.entries.forEach { time ->
                    MatrixCell(sky, time, collected = collection.isCollected(sky, time), modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

/** 表の 1 マス。集めたマスは塗りとチェック、まだのマスは枠だけ。 */
@Composable
private fun MatrixCell(sky: SkyType, time: TimeOfDay, collected: Boolean, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(DesignTokens.Radius.sm)
    val label = stringResource(if (collected) R.string.zukan_cell_collected else R.string.zukan_cell_missing, sky.displayName, time.displayName)
    Box(
        modifier = modifier
            .heightIn(min = 40.dp)
            .then(if (collected) Modifier.background(scheme.primary, shape) else Modifier.border(1.dp, scheme.outline, shape))
            .clearAndSetSemantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        if (collected) Icon(imageVector = CheckIcon, contentDescription = null, tint = scheme.onPrimary, modifier = Modifier.size(20.dp))
    }
}

/** バッジの一覧（iOS: badgesSection）。並びは [SkyBadge] の宣言の順。 */
@Composable
private fun BadgesCard(collection: SkyCollection) {
    ZukanCard {
        SectionTitle(R.string.zukan_badges_title, R.string.zukan_badges_message)
        SkyBadge.entries.forEach { badge -> BadgeRow(badge, collection) }
    }
}

/** バッジ 1 つ。達成したら塗りの丸、まだなら枠だけの丸と進み具合。読み上げは名前・達成したか・取り方の 1 文にまとめる。 */
@Composable
private fun BadgeRow(badge: SkyBadge, collection: SkyCollection) {
    val scheme = MaterialTheme.colorScheme
    val unlocked = badge.isUnlocked(collection)
    val progress = badge.progress(collection)
    val title = stringResource(badge.titleRes)
    val description = stringResource(badge.descriptionRes)
    val status = if (unlocked) {
        stringResource(R.string.zukan_badge_unlocked, title)
    } else {
        stringResource(R.string.zukan_badge_locked, title, progress.current, progress.total)
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clearAndSetSemantics { contentDescription = "$status。$description" }
            .padding(vertical = DesignTokens.Spacing.xs),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
    ) {
        Box(
            modifier = Modifier
                .size(48.dp)
                .then(if (unlocked) Modifier.background(scheme.primary, CircleShape) else Modifier.border(1.dp, scheme.outline, CircleShape)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(imageVector = badge.icon, contentDescription = null, tint = if (unlocked) scheme.onPrimary else scheme.onSurfaceVariant)
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = if (unlocked) FontWeight.Bold else FontWeight.Normal,
            )
            SupportText(description)
        }
        badge.visibleProgress(collection)?.let { SupportText(stringResource(R.string.zukan_progress, it.current, it.total)) }
    }
}

/** バッジの絵。 */
private val SkyBadge.icon: ImageVector
    get() = when (this) {
        SkyBadge.FIRST_SKY -> SparklesIcon
        SkyBadge.COLLECTOR_10 -> StackIcon
        SkyBadge.ALL_SKY_TYPES -> CloudIcon
        SkyBadge.ALL_TIMES -> ClockIcon
        SkyBadge.ALL_SEASONS -> LeafIcon
        SkyBadge.SUNSET_HUNTER, SkyBadge.SUNRISE_HUNTER -> SunIcon
        SkyBadge.STREAK_3, SkyBadge.STREAK_7, SkyBadge.STREAK_30 -> FlameIcon
    }

/** カードの見出しと補足。 */
@Composable
private fun SectionTitle(titleRes: Int, messageRes: Int) {
    Text(text = stringResource(titleRes), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
    SupportText(stringResource(messageRes))
}

/** 補足の小さい文字。 */
@Composable
private fun SupportText(text: String, textAlign: TextAlign? = null) {
    Text(text = text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = textAlign)
}
