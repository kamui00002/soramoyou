// ⭐️ 月の表の枠：月の見出し（前後の月へ）・曜日・日の並び。日のマスは使う側が描く（iOS: Views/MonthCalendarGridView.swift）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.ui.component.ChevronRightIcon
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import java.time.LocalDate
import java.time.YearMonth

/**
 * 月の表の枠。空カレンダーと空図鑑が同じものを使い、[dayCell] だけを差し替える（iOS の `MonthCalendarGridView` と同じ分け方）。
 *
 * @param displayed 表示中の月。
 * @param today 今日の暦日。今の月より先へは進めない。
 * @param dayCell 日のマス。受け取る Modifier は 7 等分の幅で、根に付ける。
 */
@Composable
internal fun MonthTable(
    displayed: YearMonth,
    today: LocalDate,
    onPreviousMonth: () -> Unit,
    onNextMonth: () -> Unit,
    modifier: Modifier = Modifier,
    dayCell: @Composable (LocalDate, Modifier) -> Unit,
) {
    Column(modifier = modifier) {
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
                        dayCell(displayed.atDay(day), Modifier.weight(1f))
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
