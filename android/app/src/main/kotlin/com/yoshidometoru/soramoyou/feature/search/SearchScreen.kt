// ⭐️ 検索の画面：ハッシュタグ・色・時間帯・空の種類の条件と、検索の結果の一覧（iOS: Views/SearchView.swift）
package com.yoshidometoru.soramoyou.feature.search

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.feature.feed.PostCard
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.ui.component.ChoiceChip
import com.yoshidometoru.soramoyou.ui.component.ColorChoice
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import com.yoshidometoru.soramoyou.ui.component.offlineRetryState
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.SkyColorPresets
import kotlinx.coroutines.flow.Flow

/**
 * 検索の画面。上から、見出し・条件（ハッシュタグ・色・時間帯・空の種類・検索のボタン）・結果を、1 本の縦の一覧に並べる。
 * iOS は条件を固定して結果を下に出すが、横向きや文字を大きくした端末で結果が見えなくなるので、全体を一緒に送れる 1 本にする。
 * 条件と結果は [viewModel] が持つので、回転・詳細からの戻り・タブの行き来で失わず、読み直さない。一覧の位置は戻る履歴の 1 枚ごとに残る。
 *
 * エミュレータ（API 36）で確かめたこと：チップでの検索・選びを外すだけの操作・0 件・鍵盤の確定での検索・電波なしの表示と再試行・
 * 詳細からの戻り・タブの往復・横向き。⚠️ 未検証：実機・TalkBack・ダークモード・文字 200%。
 *
 * @param onOpenPost 投稿の詳細を開く（結果のカードを押したとき）。
 */
@Composable
fun SearchScreen(onOpenPost: (PostId) -> Unit, viewModel: SearchViewModel, modifier: Modifier = Modifier) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val authors by viewModel.authors.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()
    // いいねは 2 つとも集める（サーバーの数が届いたときにも描き直すため）
    val liked by viewModel.liked.collectAsStateWithLifecycle()
    val likeCountOverrides by viewModel.likeCountOverrides.collectAsStateWithLifecycle()
    SearchBody(
        state = state,
        authors = authors,
        isOnline = isOnline,
        likes = LikeDisplay(liked, likeCountOverrides, viewModel.canLike),
        searchStarted = viewModel.searchStarted,
        onHashtagChange = viewModel::onHashtagChange,
        onClearHashtag = viewModel::clearHashtag,
        onColorTapped = viewModel::onColorTapped,
        onClearColor = viewModel::clearColor,
        onTimeOfDayTapped = viewModel::onTimeOfDayTapped,
        onSkyTypeTapped = viewModel::onSkyTypeTapped,
        onSearch = viewModel::search,
        onClear = viewModel::clear,
        onToggleLike = viewModel::toggleLike,
        onOpenPost = onOpenPost,
        modifier = modifier,
    )
}

/** 結果の項目（読み込み中・0 件・失敗の notice か、結果の 1 件目）の、一覧の中の番号。見出し（0）・条件の欄（1）の次。 */
private const val RESULTS_ITEM_INDEX = 2

/** 検索の画面の中身。状態と操作だけを受け取る（取得の判断は ViewModel が持つ）。 */
@Composable
private fun SearchBody(
    state: SearchUiState,
    authors: Map<Uid, AuthorDisplay>,
    isOnline: Boolean,
    likes: LikeDisplay,
    searchStarted: Flow<Unit>,
    onHashtagChange: (String) -> Unit,
    onClearHashtag: () -> Unit,
    onColorTapped: (String) -> Unit,
    onClearColor: () -> Unit,
    onTimeOfDayTapped: (TimeOfDay) -> Unit,
    onSkyTypeTapped: (SkyType) -> Unit,
    onSearch: () -> Unit,
    onClear: () -> Unit,
    onToggleLike: (PostView) -> Unit,
    onOpenPost: (PostId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val content = searchContentOf(state)
    val listState = rememberLazyListState()
    // 検索を始めたら結果の所へ送る。条件の欄が画面より高いと、結果・0 件・失敗が画面の外に出るため。
    // 送るのは ViewModel が「始めた」と知らせたときだけ（状態を見て送ると、回転・詳細からの戻り・タブの行き来でも動いてしまう）。
    // 結果の項目の番号は 2（見出し 0・条件の欄 1 の次。読み込み中・0 件・失敗は notice、結果は 1 件目）。
    // 知らせの時点では一覧がまだ古い（notice が差し込まれる前）ので、知らせでは印だけ立て、再コンポーズの後の effect で送る
    // （知らせは状態を替えた後に出るので、その effect が見る状態は検索を始めた後のもの）。
    // 読み込み中は内容が短く、末尾で止まって届かないことがあるので、読み終えたとき（isLoading が外れたとき）にもう一度送って、印を下ろす。
    // 印は remember なので、回転・戻り・タブの行き来では立たない
    var scrollPending by remember { mutableStateOf(false) }
    LaunchedEffect(searchStarted) {
        searchStarted.collect { scrollPending = true }
    }
    LaunchedEffect(scrollPending, state.isLoading) {
        if (!scrollPending) return@LaunchedEffect
        // クリアや条件なしで読み込み中が外れたときは、送る先が無いので送らない
        if (content != SearchContent.NONE) listState.scrollToItem(RESULTS_ITEM_INDEX)
        if (!state.isLoading) scrollPending = false
    }
    // 余白はフィードと同じ選び方：画面の端は screenMargin、カードの間は lg。上の余白はカード側に付けて中身と一緒に流す
    LazyColumn(
        state = listState,
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = DesignTokens.Spacing.screenMargin, end = DesignTokens.Spacing.screenMargin),
    ) {
        item(key = "title") {
            Text(
                text = stringResource(R.string.search_title),
                style = MaterialTheme.typography.headlineSmall,
                modifier = Modifier
                    .padding(vertical = DesignTokens.Spacing.sm)
                    .semantics { heading() },
            )
        }
        item(key = "criteria") {
            CriteriaSection(
                state = state,
                onHashtagChange = onHashtagChange,
                onClearHashtag = onClearHashtag,
                onColorTapped = onColorTapped,
                onClearColor = onClearColor,
                onTimeOfDayTapped = onTimeOfDayTapped,
                onSkyTypeTapped = onSkyTypeTapped,
                onSearch = onSearch,
                onClear = onClear,
            )
        }
        when (content) {
            SearchContent.NONE -> Unit
            SearchContent.LOADING -> item(key = "notice") {
                ResultNotice(title = stringResource(R.string.search_searching), loading = true)
            }
            SearchContent.EMPTY -> item(key = "notice") {
                ResultNotice(
                    title = stringResource(R.string.search_empty_title),
                    message = stringResource(R.string.search_empty_message),
                    actionLabel = stringResource(R.string.search_empty_action),
                    onAction = onClear,
                )
            }
            SearchContent.ERROR -> item(key = "notice") {
                ResultNotice(
                    title = stringResource(feedErrorMessageRes(requireNotNull(state.error))),
                    actionLabel = stringResource(R.string.action_retry),
                    onAction = onSearch,
                )
            }
            SearchContent.OFFLINE -> {
                // 失敗した時点でオフラインだった。接続が戻るまで再試行は押せず、戻ると見出しが変わる
                val retry = offlineRetryState(isOnline)
                item(key = "notice") {
                    ResultNotice(
                        title = stringResource(retry.titleRes),
                        message = stringResource(retry.messageRes),
                        actionLabel = stringResource(R.string.action_retry),
                        actionEnabled = retry.retryEnabled,
                        onAction = onSearch,
                    )
                }
            }
            SearchContent.LIST -> itemsIndexed(state.results, key = { _, post -> "post:${post.postId.value}" }) { _, post ->
                PostCard(
                    post = post,
                    author = authors[post.userId],
                    likes = likes,
                    onToggleLike = { onToggleLike(post) },
                    onClick = { onOpenPost(post.postId) },
                    // iOS の検索のカードに「…」のメニューは無い
                    moderationMenu = {},
                    modifier = Modifier.padding(top = DesignTokens.Spacing.lg),
                )
            }
        }
        // 最後のカードの下の余白
        item(key = "bottom") { Spacer(modifier = Modifier.padding(bottom = DesignTokens.Spacing.lg)) }
    }
}

/** 条件の欄（iOS の searchCriteriaSection。SearchView.swift:72-95）。 */
@Composable
private fun CriteriaSection(
    state: SearchUiState,
    onHashtagChange: (String) -> Unit,
    onClearHashtag: () -> Unit,
    onColorTapped: (String) -> Unit,
    onClearColor: () -> Unit,
    onTimeOfDayTapped: (TimeOfDay) -> Unit,
    onSkyTypeTapped: (SkyType) -> Unit,
    onSearch: () -> Unit,
    onClear: () -> Unit,
) {
    val criteria = state.criteria
    val focus = LocalFocusManager.current
    // 検索を始めるときは、入力欄のフォーカスを外して鍵盤を閉じ、結果が見えるようにする
    val submit = {
        focus.clearFocus()
        onSearch()
    }
    // チップは押すとすぐ検索し、入力欄を消す。入力欄にフォーカスが残ると、消えた欄に鍵盤が出たままになる
    val release = { focus.clearFocus() }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = DesignTokens.Spacing.sm),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
    ) {
        // ハッシュタグ。確定（鍵盤の検索）は、条件があるときだけ検索する（iOS: onSubmit。SearchView.swift:118-121）
        OutlinedTextField(
            value = criteria.hashtag,
            onValueChange = onHashtagChange,
            label = { Text(stringResource(R.string.search_hashtag_label)) },
            placeholder = { Text(stringResource(R.string.search_hashtag_hint)) },
            singleLine = true,
            trailingIcon = if (criteria.hashtag.isEmpty()) {
                null
            } else {
                {
                    IconOnlyButton(
                        imageVector = CancelIcon,
                        contentDescription = stringResource(R.string.search_hashtag_clear),
                        onClick = onClearHashtag,
                    )
                }
            },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { if (criteria.hasCriteria) submit() }),
            modifier = Modifier.fillMaxWidth(),
        )

        SectionLabel(stringResource(R.string.search_color_label))
        // 8 色。横に送る代わりに折り返す（文字を大きくしても、端の色が隠れない）
        FlowRow(modifier = Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            SkyColorPresets.forEach { preset ->
                ColorChoice(
                    preset = preset,
                    selected = criteria.color == preset.hex,
                    onClick = {
                        release()
                        onColorTapped(preset.hex)
                    },
                )
            }
        }
        criteria.color?.let { hex -> SelectedColor(hex = hex, onClear = onClearColor) }

        SectionLabel(stringResource(R.string.search_time_of_day_label))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            TimeOfDay.entries.forEach { timeOfDay ->
                ChoiceChip(
                    label = timeOfDay.displayName,
                    selected = criteria.timeOfDay == timeOfDay,
                    onClick = {
                        release()
                        onTimeOfDayTapped(timeOfDay)
                    },
                )
            }
        }

        SectionLabel(stringResource(R.string.search_sky_type_label))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
            SkyType.entries.forEach { skyType ->
                ChoiceChip(
                    label = skyType.displayName,
                    selected = criteria.skyType == skyType,
                    onClick = {
                        release()
                        onSkyTypeTapped(skyType)
                    },
                )
            }
        }

        // 検索のボタン。検索中・条件なしは押せない（iOS: SearchView.swift:286）
        Button(
            onClick = submit,
            enabled = !state.isLoading && criteria.hasCriteria,
            modifier = Modifier.fillMaxWidth(),
        ) {
            if (state.isLoading) {
                CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
            } else {
                Icon(imageVector = SearchGlassIcon, contentDescription = null)
            }
            Spacer(modifier = Modifier.width(DesignTokens.Spacing.sm))
            Text(
                text = stringResource(if (state.isLoading) R.string.search_searching else R.string.search_action),
                textAlign = TextAlign.Center,
            )
        }
        // 条件があればクリア、無ければ案内（iOS: SearchView.swift:288-300）
        if (criteria.hasCriteria) {
            TextButton(onClick = onClear, modifier = Modifier.align(Alignment.CenterHorizontally)) {
                Text(stringResource(R.string.search_clear), textAlign = TextAlign.Center)
            }
        } else {
            Text(
                text = stringResource(R.string.search_prompt),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.align(Alignment.CenterHorizontally),
            )
        }
    }
}

/** 条件の見出し（「色」「時間帯」「空の種類」）。TalkBack の見出しの移動で飛べる。 */
@Composable
private fun SectionLabel(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.titleSmall,
        modifier = Modifier.semantics { heading() },
    )
}

/** 「選択中: #0000FF」と、選びを外す「クリア」（iOS: SearchView.swift:171-186）。検索はしない。 */
@Composable
private fun SelectedColor(hex: String, onClear: () -> Unit) {
    val preset = SkyColorPresets.firstOrNull { it.hex == hex }
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        if (preset != null) {
            Box(
                modifier = Modifier
                    .size(20.dp)
                    .clip(CircleShape)
                    .background(preset.color),
            )
        }
        Text(
            text = stringResource(R.string.search_color_selected, hex),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        TextButton(onClick = onClear) { Text(stringResource(R.string.search_color_clear), textAlign = TextAlign.Center) }
    }
}

/**
 * 結果の欄の、読み込み中・0 件・失敗の表示。一覧の中に置くので、StateContents の部品（空いている場所いっぱいに広がる）ではなく素の部品で書く。
 * 見出しは変わったときに TalkBack が読み上げる。
 *
 * @param actionLabel 操作のボタンの文言。null ならボタンを出さない。
 */
@Composable
private fun ResultNotice(
    title: String,
    modifier: Modifier = Modifier,
    message: String? = null,
    loading: Boolean = false,
    actionLabel: String? = null,
    actionEnabled: Boolean = true,
    onAction: () -> Unit = {},
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = DesignTokens.Spacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        if (loading) CircularProgressIndicator()
        Text(
            text = title,
            style = MaterialTheme.typography.titleMedium,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
        if (message != null) {
            Text(
                text = message,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
        if (actionLabel != null) {
            Button(onClick = onAction, enabled = actionEnabled) { Text(actionLabel, textAlign = TextAlign.Center) }
        }
    }
}
