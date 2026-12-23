// ⭐️ 空カレンダーの画面：月の表・撮った日の写真・今日の印・日を押すとその日の投稿の一覧（iOS: Views/SkyCalendarDiaryView.swift の本人用）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.component.ChevronRightIcon
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette
import java.time.LocalDate
import java.time.YearMonth

/** カレンダーの面の幅の上限。横向き・大きな画面で、マスが写真として大きくなりすぎないようにする（幅の上限は文字の伸びを妨げない）。 */
private val CONTENT_MAX_WIDTH = 560.dp

/** 日のマスの押せる大きさの下限（高さ。幅は 7 等分）。 */
private val CELL_MIN_SIZE = 48.dp

/**
 * 自分の空カレンダーの画面。月の表の日のマスに、その日に撮った（撮影日が無ければ投稿した）空の写真が並ぶ。
 * 写真のある日を押すと、その日の投稿の一覧を、この画面の中で出す（行き先は増やさない）。端末の戻る操作・「戻る」で一覧を閉じ、
 * もう一度で画面を閉じる。一覧から投稿を押すと詳細を開く。
 *
 * 表示中の月と開いている日は rememberSaveable で持つ（回転・ダークモードの切り替え・詳細から戻る・プロセスの終了でも残り、読み直さない）。
 * 月の表の送った位置は、日の一覧を開いている間も画面の側で持ち、閉じて戻ったときに残す（一覧を出す間は表が合成から外れるため）。
 * 読み込みは ViewModel が 1 回だけ行う。
 *
 * エミュレータで確かめたこと：月の表と、日を押して開くその日の一覧。
 * ⚠️ 未検証：実機・TalkBack・ダークモード・文字 200%。
 *
 * @param state 読み込みの状態と、暦日ごとの投稿。
 * @param today 今日の暦日。画面の中で時計を読まず、ViewModel が時間帯つきで持つものを受ける（開いたまま日付が変わっても、画面がまた前に出たときに追いつく）。
 * @param isOnline 接続の有無（オフラインで失敗した後の表示が、接続の回復で再試行を押せるようにする）。
 * @param onRetry 失敗の表示の再試行。
 * @param onBack この画面を閉じる。
 * @param onOpenPost 投稿の詳細を開く。
 */
@Composable
fun SkyCalendarScreen(
    state: SkyCalendarUiState,
    today: LocalDate,
    isOnline: Boolean,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    onOpenPost: (PostId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val currentMonth = YearMonth.from(today)
    var monthIndex by rememberSaveable { mutableStateOf(MonthGrid.indexOf(currentMonth)) }
    // 開いている日（エポックからの日数。null は開いていない）
    var openedEpochDay by rememberSaveable { mutableStateOf<Long?>(null) }

    // 月の表の送った位置。日の一覧を出している間は MonthContent が合成から外れるので、ここで持って、戻ったときに残す
    val monthScrollState = rememberScrollState()

    val displayed = MonthGrid.monthOfIndex(monthIndex.coerceAtMost(MonthGrid.indexOf(currentMonth)))
    val openedDay = openedEpochDay?.let { LocalDate.ofEpochDay(it) }
    val dayPosts = openedDay?.let { state.postsByDay[it] }.orEmpty()
    val content = calendarContentOf(state)
    val showingDay = openedDay != null && dayPosts.isNotEmpty()

    // 開いた日の投稿が全部消えたら（その場で削除したなど）、開いた日の印も消す。残すと、後で同じ日に投稿したとき、押していないのに一覧が開く。
    // 読み込み中・失敗のあいだは消さない（プロセスの復元の後、読み終わる前は、投稿がまだ無いだけ）
    LaunchedEffect(openedEpochDay, content, dayPosts.size) {
        if (openedEpochDay != null && shouldCloseOpenedDay(content, dayPosts.size)) openedEpochDay = null
    }

    BackHandler(enabled = showingDay) { openedEpochDay = null }

    Column(modifier = modifier.fillMaxSize()) {
        TextButton(
            onClick = { if (showingDay) openedEpochDay = null else onBack() },
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.sm),
        ) {
            Text(stringResource(R.string.action_back))
        }
        if (openedDay != null && dayPosts.isNotEmpty()) {
            ScreenTitle(stringResource(R.string.calendar_day_title, openedDay.year, openedDay.monthValue, openedDay.dayOfMonth))
            DayPostsList(dayPosts, onOpenPost)
        } else {
            ScreenTitle(stringResource(R.string.calendar_title))
            when (content) {
                CalendarContent.LOADING -> LoadingContent()
                CalendarContent.ERROR -> ErrorContent(
                    onRetry = onRetry,
                    message = stringResource(feedErrorMessageRes(requireNotNull(state.error))),
                )
                CalendarContent.OFFLINE -> OfflineContent(isOnline = isOnline, onRetry = onRetry)
                CalendarContent.MONTH -> MonthContent(
                    scrollState = monthScrollState,
                    postsByDay = state.postsByDay,
                    displayed = displayed,
                    today = today,
                    onPreviousMonth = { monthIndex = MonthGrid.indexOf(displayed) - 1 },
                    onNextMonth = { monthIndex = MonthGrid.indexOf(displayed) + 1 },
                    onOpenDay = { day -> openedEpochDay = day.toEpochDay() },
                )
            }
        }
    }
}

/** 画面の見出し。TalkBack には見出しとして読ませる。 */
@Composable
private fun ScreenTitle(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.headlineSmall,
        modifier = Modifier
            .padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm)
            .semantics { heading() },
    )
}

/**
 * 使い方の案内・月の表・（その月に投稿が無いときの）空の案内。縦に送れる。
 * 7 列のマスが 360dp の幅でも 48dp になるよう、左右の余白は小さく取る（画面 8dp＋カード 4dp）。
 */
@Composable
private fun MonthContent(
    scrollState: ScrollState,
    postsByDay: Map<LocalDate, List<PostView>>,
    displayed: YearMonth,
    today: LocalDate,
    onPreviousMonth: () -> Unit,
    onNextMonth: () -> Unit,
    onOpenDay: (LocalDate) -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(scrollState)
            .padding(horizontal = DesignTokens.Spacing.sm),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = CONTENT_MAX_WIDTH)
                .fillMaxWidth()
                .padding(bottom = DesignTokens.Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            IntroCard()
            MonthCard(postsByDay, displayed, today, onPreviousMonth, onNextMonth, onOpenDay)
            if (!CalendarDiaryService.hasPosts(postsByDay, displayed)) EmptyMonthCard()
        }
    }
}

/** 使い方の案内（iOS: introSection）。 */
@Composable
private fun IntroCard() {
    Surface(
        shape = RoundedCornerShape(DesignTokens.Radius.xl),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier.padding(DesignTokens.Spacing.md),
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            Icon(imageVector = CalendarIcon, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
            Column(verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                Text(
                    text = stringResource(R.string.calendar_intro_title),
                    style = MaterialTheme.typography.titleSmall,
                )
                Text(
                    text = stringResource(R.string.calendar_intro_message),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

/** その月に投稿が 1 件も無いときの案内（iOS: emptyMonthSection。本人用の呼びかけを含む）。 */
@Composable
private fun EmptyMonthCard() {
    Surface(
        shape = RoundedCornerShape(DesignTokens.Radius.xl),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(DesignTokens.Spacing.md),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            Icon(
                imageVector = CloudIcon,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(40.dp),
            )
            Text(
                text = stringResource(R.string.calendar_month_empty_title),
                style = MaterialTheme.typography.titleMedium,
                textAlign = TextAlign.Center,
            )
            Text(
                text = stringResource(R.string.calendar_month_empty_message),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
    }
}

/** 月の見出し（前後の月へ）・曜日・日のマス（iOS: MonthCalendarGridView）。 */
@Composable
private fun MonthCard(
    postsByDay: Map<LocalDate, List<PostView>>,
    displayed: YearMonth,
    today: LocalDate,
    onPreviousMonth: () -> Unit,
    onNextMonth: () -> Unit,
    onOpenDay: (LocalDate) -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(DesignTokens.Radius.xl),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(horizontal = DesignTokens.Spacing.xs, vertical = DesignTokens.Spacing.sm)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconOnlyButton(
                    imageVector = ChevronLeftIcon,
                    contentDescription = stringResource(R.string.calendar_previous_month),
                    onClick = onPreviousMonth,
                )
                Text(
                    text = stringResource(R.string.calendar_month_title, displayed.year, displayed.monthValue),
                    style = MaterialTheme.typography.titleSmall,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .weight(1f)
                        .semantics { heading() },
                )
                // 今の月より先へは進めない（押せないときは IconButton が薄く表示し、TalkBack にも使えないと伝える）
                IconOnlyButton(
                    imageVector = ChevronRightIcon,
                    contentDescription = stringResource(R.string.calendar_next_month),
                    onClick = onNextMonth,
                    enabled = MonthGrid.canMoveToNext(displayed, today),
                )
            }
            WeekdayHeader()
            MonthGrid.cells(displayed).chunked(MonthGrid.COLUMNS).forEach { week ->
                Row(modifier = Modifier.fillMaxWidth()) {
                    week.forEach { day ->
                        if (day == null) {
                            Box(modifier = Modifier.weight(1f))
                        } else {
                            val date = displayed.atDay(day)
                            DayCell(
                                day = day,
                                posts = postsByDay[date].orEmpty(),
                                isToday = date == today,
                                onClick = { onOpenDay(date) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
            }
        }
    }
}

/** 曜日の見出し（日曜始まりの固定。iOS: MonthCalendarGridView.swift:40）。 */
@Composable
private fun WeekdayHeader() {
    val labels = listOf(
        R.string.calendar_weekday_sunday,
        R.string.calendar_weekday_monday,
        R.string.calendar_weekday_tuesday,
        R.string.calendar_weekday_wednesday,
        R.string.calendar_weekday_thursday,
        R.string.calendar_weekday_friday,
        R.string.calendar_weekday_saturday,
    )
    Row(modifier = Modifier.fillMaxWidth()) {
        labels.forEach { label ->
            Text(
                text = stringResource(label),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

/**
 * 日のマス 1 つ（iOS: dayCell・dayCellBody）。
 * - 投稿のある日は、その日の一番新しい投稿の 1 枚目の写真（サムネイル優先）を敷き、左上に日付、同じ日に 2 件以上あれば右下に重なりのしるし
 * - 投稿の無い日は、薄い枠と日付だけ（押せない）
 * - 今日は輪郭の線で示す（色だけに頼らず、読み上げにも「今日」を入れる）
 *
 * 読み上げは `calendar_cell_*` の文言を日・今日・投稿の件数の順につなげた 1 文（iOS の accessibilityLabel と同じ）。
 * 押せる範囲はマス全体（見た目の余白も含む）で、高さは 48dp 以上。
 */
@Composable
private fun DayCell(day: Int, posts: List<PostView>, isToday: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(DesignTokens.Radius.sm)
    val dayText = stringResource(R.string.calendar_cell_day, day)
    val todayText = stringResource(R.string.calendar_cell_today)
    val postsText = stringResource(R.string.calendar_cell_posts, posts.size)
    val label = dayText + (if (isToday) todayText else "") + (if (posts.isNotEmpty()) postsText else "")
    val tap = if (posts.isEmpty()) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick)
    Box(
        modifier = modifier
            .heightIn(min = CELL_MIN_SIZE)
            .aspectRatio(1f)
            .then(tap)
            .padding(horizontal = 2.dp, vertical = 3.dp),
    ) {
        var face = Modifier.fillMaxSize().clip(shape)
        if (posts.isEmpty()) face = face.border(1.dp, MaterialTheme.colorScheme.outline, shape)
        if (isToday) face = face.border(2.dp, MaterialTheme.colorScheme.onSurface, shape)
        Box(modifier = face.clearAndSetSemantics { contentDescription = label }) {
            val cover = posts.firstOrNull()?.coverImage
            if (cover == null) {
                Text(
                    text = day.toString(),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.align(Alignment.Center),
                )
            } else {
                AsyncImage(
                    model = cover.listUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .fillMaxSize()
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                )
                // 日付と重なりのしるしは、写真の上に載る札なので、写真の札と同じ色の一式（白い写真の上でも読める）
                val badge = LocalSkyPalette.current.photoBadge
                Surface(
                    shape = RoundedCornerShape(3.dp),
                    color = badge.scrim,
                    contentColor = badge.text,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(2.dp),
                ) {
                    Text(
                        text = day.toString(),
                        style = MaterialTheme.typography.labelSmall,
                        modifier = Modifier.padding(horizontal = 3.dp, vertical = 1.dp),
                    )
                }
                if (posts.size > 1) {
                    Surface(
                        shape = RoundedCornerShape(50),
                        color = badge.scrim,
                        contentColor = badge.text,
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(2.dp),
                    ) {
                        Icon(imageVector = StackIcon, contentDescription = null, modifier = Modifier.padding(3.dp).size(12.dp))
                    }
                }
            }
        }
    }
}

/**
 * その日の投稿の一覧（iOS: DayPostsListView）。1 件が 1 行（写真・キャプション・枚数）で、押すと詳細を開く。
 * 投稿 ID が重なっても落ちないよう、重なりは 1 件にまとめて並べる。
 */
@Composable
private fun DayPostsList(posts: List<PostView>, onOpenPost: (PostId) -> Unit) {
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.sm),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        items(posts.distinctBy { it.postId }, key = { it.postId.value }) { post ->
            DayPostRow(post, onClick = { onOpenPost(post.postId) })
        }
    }
}

/** 一覧の 1 行。キャプションが無いときは「キャプションなし」。文字が増えても行が伸びる（行数を固定しない）。 */
@Composable
private fun DayPostRow(post: PostView, onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(DesignTokens.Radius.lg),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .clickable(role = Role.Button, onClick = onClick)
                .padding(DesignTokens.Spacing.sm),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        ) {
            AsyncImage(
                model = post.coverImage.listUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(56.dp)
                    .clip(RoundedCornerShape(DesignTokens.Radius.sm))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
                val caption = post.caption
                if (!caption.isNullOrEmpty()) {
                    // 長い説明（最大 2000 文字）で行が伸びすぎないよう 2 行まで。全文は詳細で読める（iOS: lineLimit(2)）
                    Text(text = caption, style = MaterialTheme.typography.bodyMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                } else {
                    Text(
                        text = stringResource(R.string.calendar_no_caption),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Text(
                    text = stringResource(R.string.calendar_post_images, post.images.size),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Icon(imageVector = ChevronRightIcon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
