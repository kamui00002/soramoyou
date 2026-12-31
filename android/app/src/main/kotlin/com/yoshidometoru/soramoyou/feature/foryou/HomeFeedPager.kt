// ⭐️ ホームの「すべて／あなた向け」の切り替えと、左右のめくり（android-for-you 要件 1・2・9）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull

/**
 * 読み上げで知らせる文。
 *
 * @property onceFor この一覧の番号の間は、同じ知らせを 1 回だけにする印。null なら、この文に変わるたびに読む。
 */
internal data class ForYouNotice(val text: String, val onceFor: Long? = null)

/**
 * 切り替えと、2 つのページ。選んだ側の正は [selected]（ViewModel）だけで、めくりの位置はそれに合わせる。
 *
 * めくりの位置は保存しない（`remember` だけ）。保存された位置でページだけが戻り、[selected] とずれるのを避けるため。
 *
 * @param notice 読み上げで知らせる文。null なら知らせるものが無い。
 * @param onPressed 切り替えを押した。
 * @param onSettled めくりが止まった。押した後に止まったときも呼ぶ（同じ側なので、受け取る側は何もしない）。
 */
@Composable
internal fun HomeFeedPager(
    selected: HomeFeedSegment,
    notice: ForYouNotice?,
    onPressed: (HomeFeedSegment) -> Unit,
    onSettled: (HomeFeedSegment) -> Unit,
    page: @Composable (HomeFeedSegment) -> Unit,
) {
    val pager = remember { PagerState(currentPage = selected.ordinal) { HomeFeedSegment.entries.size } }
    // 押した後の動きの途中の数と、画面が最後に合わせた側。どちらも状態で持つ（普通の変数だと、変わったことが下の snapshotFlow に伝わらない）
    var tapping by remember { mutableIntStateOf(0) }
    var aligned by remember { mutableStateOf(selected) }
    val currentSelected by rememberUpdatedState(selected)
    val currentOnSettled by rememberUpdatedState(onSettled)

    // 選んだ側に、ページを合わせる
    LaunchedEffect(selected) {
        if (settledSegmentOf(pager.isScrollInProgress, tapping = 0, aligned = true, pager.currentPageOffsetFraction, pager.currentPage) == selected) {
            aligned = selected
            return@LaunchedEffect
        }
        tapping++
        try {
            pager.animateScrollToPage(selected.ordinal)
        } finally {
            tapping--
            aligned = selected
        }
    }
    // 指などで止まったページに、選んだ側を合わせる
    LaunchedEffect(pager) {
        snapshotFlow {
            settledSegmentOf(pager.isScrollInProgress, tapping, aligned == currentSelected, pager.currentPageOffsetFraction, pager.currentPage)
        }.filterNotNull().collect { currentOnSettled(it) }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        SegmentRow(selected, onPressed)
        ForYouAnnouncement(notice)
        HorizontalPager(state = pager, modifier = Modifier.weight(1f).fillMaxWidth()) { index ->
            val segment = HomeFeedSegment.entries[index]
            // めくりの途中は隣のページも組み立てられる。選ばれていない側は読み上げない
            Box(modifier = if (segment == selected) Modifier.fillMaxSize() else Modifier.fillMaxSize().clearAndSetSemantics {}) {
                page(segment)
            }
        }
    }
}

/** 2 つの切り替え。選んだ側は、色のほかにチェックの印でも示す（部品の既定）。文字が大きいときは、高い方に高さをそろえる。 */
@Composable
private fun SegmentRow(selected: HomeFeedSegment, onPressed: (HomeFeedSegment) -> Unit) {
    SingleChoiceSegmentedButtonRow(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = DesignTokens.Spacing.screenMargin, vertical = DesignTokens.Spacing.xs)
            .height(IntrinsicSize.Min),
    ) {
        HomeFeedSegment.entries.forEachIndexed { index, segment ->
            SegmentedButton(
                selected = segment == selected,
                onClick = { onPressed(segment) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = HomeFeedSegment.entries.size),
                modifier = Modifier.heightIn(min = 48.dp).fillMaxHeight(),
            ) {
                Text(stringResource(segment.labelRes), style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

private val HomeFeedSegment.labelRes: Int
    get() = when (this) {
        HomeFeedSegment.ALL -> R.string.for_you_segment_all
        HomeFeedSegment.FOR_YOU -> R.string.for_you_segment_for_you
    }

/**
 * 「あなた向け」の状態の変化を、画面と同じ文で読み上げる。目に見える表示は無い。
 * 大きさ 0 の部品は読まれないので 1dp にする。文が無い間は説明を付けない（空の文は、何も読まない止まり所になる）。
 * 読み終わる頃に文を外す（残すと、指でなぞったときの余分な止まり所になる）。
 * 画面を組み立てた時点の文は読まない（ほかの画面から戻る・回転するたびに同じ知らせを読まないため）。
 * 一部の失敗は、続きの失敗を再試行すると同じ文に戻る。新しい失敗ではないので、同じ一覧の間は読み直さない（[ForYouNotice.onceFor]）。
 */
@Composable
private fun ForYouAnnouncement(notice: ForYouNotice?) {
    var previous by remember { mutableStateOf(notice) }
    var spokenFor by remember { mutableStateOf(notice?.onceFor) }
    var announced by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(notice) {
        announced = null
        if (notice == previous) return@LaunchedEffect
        previous = notice
        if (notice == null || (notice.onceFor != null && notice.onceFor == spokenFor)) return@LaunchedEffect
        // 部品が入れ替わるのと同時に出すと、知らせが届かないことがある。すぐ終わる読み込みを読まないためでもある
        delay(ANNOUNCEMENT_DELAY_MS)
        announced = notice.text
        if (notice.onceFor != null) spokenFor = notice.onceFor
        delay(ANNOUNCEMENT_HOLD_MS)
        announced = null
    }
    val text = announced
    Box(
        Modifier.size(1.dp).semantics {
            liveRegion = LiveRegionMode.Polite
            if (text != null) contentDescription = text
        },
    )
}

private const val ANNOUNCEMENT_DELAY_MS = 500L
private const val ANNOUNCEMENT_HOLD_MS = 5_000L

/**
 * [state] で読み上げる文。無ければ null。続きの読み込み中は、送るたびに読まれてうるさいので知らせない。
 * オフラインの表示は見出しが自分で知らせるので、二重にしない。
 */
@Composable
internal fun forYouNoticeOf(state: ForYouUiState): ForYouNotice? = when (forYouContentOf(state)) {
    FeedContent.LOADING -> ForYouNotice(stringResource(R.string.state_loading))
    FeedContent.EMPTY ->
        ForYouNotice("${stringResource(R.string.for_you_empty_title)}\n${stringResource(forYouEmptyMessageRes(state.followsAny))}")
    FeedContent.ERROR -> state.failure?.let { ForYouNotice(stringResource(feedErrorMessageRes(it.error))) }
    FeedContent.OFFLINE -> null
    FeedContent.LIST -> when {
        state.loading == ForYouLoading.HEAD -> ForYouNotice(stringResource(R.string.state_loading))
        state.error != null ->
            ForYouNotice(stringResource(if (state.error.offline) R.string.offline_title else feedErrorMessageRes(state.error.error)))
        state.partialError != null -> ForYouNotice(stringResource(R.string.for_you_partial_failed), onceFor = state.listNumber)
        else -> null
    }
}
