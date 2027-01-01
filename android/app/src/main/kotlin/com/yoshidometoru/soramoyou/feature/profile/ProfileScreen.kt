// ⭐️ 自分と他人のプロフィールの画面：見出し（名前・アイコン・自己紹介・投稿数・フォロワーとフォロー中の人数・フォローのボタン）と投稿の一覧、上の帯の「…」（タスク 15.2・要件 10.1〜10.4・16.2・16.3）（android-ui-ios-parity タスク 11.3・要件 2.1・5.1・5.2・8.3）（android-follow 要件 1・2・7）
package com.yoshidometoru.soramoyou.feature.profile

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.FeedContent
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.feature.feed.feedContentOf
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.follow.FollowButton
import com.yoshidometoru.soramoyou.feature.follow.FollowButtonState
import com.yoshidometoru.soramoyou.feature.follow.FollowLoadFailedNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowOfflineNotice
import com.yoshidometoru.soramoyou.feature.follow.FollowTargetKind
import com.yoshidometoru.soramoyou.ui.component.ButtonLook
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.GlassButton
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.component.glassSurface
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette

/**
 * 見出しのカードに出す、この人へのフォローの状態と操作（他人のプロフィールだけ）。
 *
 * @property locked 画面の都合で押せなくするか（ブロックの確認中・送信中と、できた後）。
 * @property onRetry 読めなかった状態だけを読み直す。
 */
data class ProfileFollow(
    val state: FollowButtonState,
    val locked: Boolean,
    val onSetFollowing: (Boolean) -> Unit,
    val onRetry: () -> Unit,
)

/**
 * プロフィールの画面（自分・他人の両方）。上に戻るボタン（と [title]。下のタブの一番上の画面では戻るを出さない）、その下に見出しと投稿の一覧を出す。
 * 見出しと入口のカードは、投稿と一緒に縦に送る（iOS と同じ。上に固定すると、横向きでは高さが足りず、下の入口と一覧が消える）。上の帯は固定。
 * 見出しと一覧は別々に読み込むので、片方の失敗でもう片方を隠さない。一覧の表示はフィードと同じ [feedContentOf] で決める。
 *
 * エミュレータで確かめた範囲（2026-12-25）：縦・横・文字 200% の並び、続きの取得と再試行、オフライン、0 件、TalkBack の順番。
 * ⚠️ 未検証：実機・引っ張って更新の手触り。
 *
 * @param title 見出しの上に出す画面の名前（自分のプロフィールだけ「プロフィール」。他人は null で出さない）。
 * @param isOnline 接続の有無。オフラインで失敗した後の表示（OfflineContent）が、接続の回復で再試行を押せるようにするのに使う。
 * @param onRefresh 引っ張って更新・一覧の全面の再試行。
 * @param onRetryHeader 見出しの失敗の再試行。
 * @param showDisplayModeToggle 投稿の「リスト表示／グリッド表示」の切り替えを出すか。iOS は自分のプロフィール（ProfileView）にだけ切り替えがあり、
 *   他人のプロフィール（UserProfileView）は格子だけなので、既定は自分の画面だけで渡される [title] の有無で決める（他人は title が null）。
 * @param likeCountOf リスト表示に出すいいね数。自分のプロフィールは、詳細などで押した結果の数を渡す（既定は読み込んだ数。0 未満は 0：要件 9.1）。
 * @param onBack 前の画面へ戻る。null なら「戻る」を出さない（下のタブの一番上の画面：戻る先が無い）。
 * @param onOpenSettings 設定を開く。null なら設定の入口を出さない（下のタブの一番上のプロフィールだけで出す）。
 * @param zukanEntry 見出しのカードの下に置く「空図鑑を見る」。受け取る Modifier はカードの面（ガラス）で、根に付ける。null なら場所も作らない。
 * @param reactedEntry その下に置く「反応してくれた人を見る」。作りは [zukanEntry] と同じ。
 * @param favoritesEntry その下に置く「私のお気に入りの空」。作りは [zukanEntry] と同じ。
 * @param calendarEntry 一番下に置く「空カレンダーを見る」。作りは [zukanEntry] と同じ。
 * @param onEdit プロフィール編集を開く。null なら編集の導線を出さない（他人のプロフィールと、編集の書き込みが無効なビルド：タスク 16.3）。
 * @param onOpenFollowList フォロワーかフォロー中の一覧を開く。null なら 2 つの人数を出さない。
 * @param follow この人へのフォロー。null なら何も出さない（自分のプロフィール）。
 * @param moderationMenu 上の帯の右に置く「…」。見出しの成否に関わらず出す。null なら場所も作らない。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProfileScreen(
    title: String?,
    header: ProfileHeaderState,
    posts: FeedUiState,
    isOnline: Boolean,
    onRefresh: () -> Unit,
    onLoadMore: () -> Unit,
    onRetryHeader: () -> Unit,
    onOpenPost: (PostId) -> Unit,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    onEdit: (() -> Unit)? = null,
    onOpenSettings: (() -> Unit)? = null,
    zukanEntry: (@Composable (Modifier) -> Unit)? = null,
    calendarEntry: (@Composable (Modifier) -> Unit)? = null,
    showDisplayModeToggle: Boolean = title != null,
    likeCountOf: (PostView) -> Long = { it.likesCount.coerceAtLeast(0L) },
    onOpenFollowList: ((FollowListKind) -> Unit)? = null,
    follow: ProfileFollow? = null,
    moderationMenu: (@Composable () -> Unit)? = null,
    reactedEntry: (@Composable (Modifier) -> Unit)? = null,
    favoritesEntry: (@Composable (Modifier) -> Unit)? = null,
) {
    // 投稿の並べ方。最初はグリッド。詳細から戻ってきても保つ（rememberSaveable）。切り替えは見せ方だけで、読み直さない
    var displayMode by rememberSaveable { mutableStateOf(ProfileDisplayMode.GRID) }
    Column(modifier = modifier.fillMaxSize()) {
        // 上の帯。文字を大きくして 1 行に収まらないときは、順序（戻る → 題 → プロフィール編集 → 設定 → 並べ方の切り替え）を保ったまま次の行へ折り返す
        // （android-ui-ios-parity 13.1。1 行の Row だと、文字 200% で両側のボタンが幅を取り、題の「プロフィール」が 1 文字ずつ縦に並んだ）。
        // フィードの見出しの行と同じ形：外の FlowRow の子は「戻ると題」と「プロフィール編集」の 2 つにする。
        // 1 行に収まるときは、両端に寄せる並べ方で、戻ると題が左・プロフィール編集が右になり、今の見た目と同じになる
        FlowRow(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = DesignTokens.Spacing.sm),
            horizontalArrangement = Arrangement.SpaceBetween,
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                // 戻るは文字のボタン（アイコンの部品は依存に無い：投稿詳細と同じ）。端末の戻る操作でも戻れる
                onBack?.let { TextButton(onClick = it) { Text(stringResource(R.string.action_back)) } }
                // 戻るが無いときは、題の左端を下の見出しのカードにそろえる（帯の余白 sm と合わせて md）
                val titleStart = if (onBack == null) DesignTokens.Spacing.sm else 0.dp
                title?.let { Text(it, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = titleStart)) }
            }
            // 右側（編集・設定・並べ方の切り替え・他人のプロフィールの「…」）。どれも無ければ出さない。ここも FlowRow にして、文字 200% でも折り返す
            // （外の子は 2 つのまま。並びは iOS のメニューと同じ：ProfileView.swift:109-139）
            if (onEdit != null || onOpenSettings != null || showDisplayModeToggle || moderationMenu != null) {
                FlowRow(itemVerticalAlignment = Alignment.CenterVertically) {
                    onEdit?.let { TextButton(onClick = it) { Text(stringResource(R.string.action_edit_profile)) } }
                    onOpenSettings?.let { TextButton(onClick = it) { Text(stringResource(R.string.settings_title)) } }
                    // 文言は押すと起こること（今と逆の並べ方）
                    if (showDisplayModeToggle) {
                        TextButton(onClick = { displayMode = displayMode.toggled() }) {
                            Text(stringResource(displayMode.switchLabelRes))
                        }
                    }
                    moderationMenu?.invoke()
                }
            }
        }
        // 引っ張って更新の表示は、投稿があるときの読み直しだけに出す（投稿が無いときは LoadingContent が出る）
        PullToRefreshBox(
            isRefreshing = posts.isRefreshing && posts.posts.isNotEmpty(),
            onRefresh = onRefresh,
            modifier = Modifier.weight(1f),
        ) {
            // 一覧の先頭（投稿があるとき）か、状態の表示の上（無いとき）に出す見出し
            val top: @Composable () -> Unit = {
                Column {
                    ProfileHeader(header, isOnline, onRetryHeader, onOpenFollowList, follow)
                    ProfileEntries(listOfNotNull(zukanEntry, reactedEntry, favoritesEntry, calendarEntry))
                }
            }
            // 状態の表示の再試行は、ガラスのボタンで出す（android-ui-ios-parity 要件 2.1。文言と読み上げは同じ）
            when (feedContentOf(posts)) {
                FeedContent.LOADING -> StateWithHeader(top) { LoadingContent(it) }
                FeedContent.ERROR -> StateWithHeader(top) {
                    ErrorContent(
                        onRetry = onRefresh,
                        modifier = it,
                        message = stringResource(feedErrorMessageRes(requireNotNull(posts.error))),
                        buttonLook = ButtonLook.GLASS,
                    )
                }
                FeedContent.OFFLINE -> StateWithHeader(top) {
                    OfflineContent(isOnline = isOnline, onRetry = onRefresh, modifier = it, buttonLook = ButtonLook.GLASS)
                }
                FeedContent.EMPTY -> StateWithHeader(top) { EmptyContent(modifier = it, message = stringResource(R.string.feed_empty_title)) }
                FeedContent.LIST -> when (displayMode) {
                    ProfileDisplayMode.GRID -> ProfilePostGrid(posts, onLoadMore, onOpenPost, header = top) { PostsFooter(posts, onLoadMore) }
                    ProfileDisplayMode.LIST -> ProfilePostList(
                        state = posts,
                        onLoadMore = onLoadMore,
                        onOpenPost = onOpenPost,
                        likeCountOf = likeCountOf,
                        // カードの面は、フィードの投稿のカードと同じガラス（ガラスを使えるのはこのファイルだけ）
                        cardModifier = Modifier.glassSurface(LocalSkyPalette.current.glass.postCard),
                        header = top,
                    ) { PostsFooter(posts, onLoadMore) }
                }
            }
        }
    }
}

/** 見出しのカードの下に置く入口のカード（空図鑑・空カレンダーなど）。上の間は見出しのカード（2 つ目からは前のカード）の外の余白が持つので、左右と下だけに付ける。 */
@Composable
private fun ProfileEntries(entries: List<@Composable (Modifier) -> Unit>) {
    entries.forEach { entry ->
        Box(
            modifier = Modifier.padding(
                start = DesignTokens.Spacing.md,
                end = DesignTokens.Spacing.md,
                bottom = DesignTokens.Spacing.md,
            ),
        ) {
            entry(Modifier.fillMaxWidth().glassSurface(LocalSkyPalette.current.glass.card))
        }
    }
}

/**
 * 投稿の一覧が無いとき（読み込み中・空・失敗・オフライン）に、見出しの下へ状態の表示を出す。見出しが高いとき（横向き・大きな文字）は、
 * 場所の半分までにしてその中で縦に送る（GalleryScreen の StateWithHeader と同じ形）。
 * 状態の表示は自分で縦に送る面を持ち、高さの上限が無い親の中には置けないので、見出しと 1 つにつなげて送ることはしない。
 */
@Composable
private fun StateWithHeader(header: @Composable () -> Unit, content: @Composable (Modifier) -> Unit) {
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        // Column の中では外側の maxHeight を受け手なしで読めない（レイアウトの範囲の決まり）ので、先に受けておく
        val headerMaxHeight = maxHeight / 2
        Column(modifier = Modifier.fillMaxSize()) {
            Box(modifier = Modifier.heightIn(max = headerMaxHeight).verticalScroll(rememberScrollState())) { header() }
            content(Modifier.weight(1f))
        }
    }
}

/**
 * 見出し。名前・アイコン・投稿数・フォロワーとフォロー中の人数（押すと一覧を開く）と、あれば自己紹介。他人なら、その下にフォローのボタン。
 * 読み込み中・失敗は、一覧を隠さないよう見出しの場所だけに小さく出す
 * （StateContents の 4 つは空いている場所いっぱいに広がるので、ここでは使わない）。
 *
 * 見出しの場所を、カードのガラス（色の一式の glass の card・角丸 20dp）で包む（android-ui-ios-parity 要件 2.1・5.1・5.2）。
 * 読み込み中・失敗のときも、同じカードの中に出す（見出しの場所の形が、状態で変わらないように）。
 * - 余白：カードの外は md（16dp）、カードの内側は cardPadding（16dp）。中の要素の間とアイコンの横の間は今の値のまま
 * - ガラスの面は修飾子だけで描くので、意味の節が増えず、読み上げの順は今のまま（要件 6.3）
 * - 失敗の再試行は、ガラスのボタンで出す（オフラインのあいだ押せないときは、ガラスのボタンの決まりどおり全体が薄くなる）
 */
@Composable
private fun ProfileHeader(
    header: ProfileHeaderState,
    isOnline: Boolean,
    onRetry: () -> Unit,
    onOpenFollowList: ((FollowListKind) -> Unit)?,
    follow: ProfileFollow?,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(DesignTokens.Spacing.md)
            .glassSurface(LocalSkyPalette.current.glass.card)
            .padding(DesignTokens.Spacing.cardPadding),
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        when (header) {
            ProfileHeaderState.Loading -> CircularProgressIndicator(modifier = Modifier.align(Alignment.CenterHorizontally))
            is ProfileHeaderState.Failed -> {
                Text(
                    text = stringResource(if (header.failedWhileOffline) R.string.offline_title else feedErrorMessageRes(header.error)),
                    textAlign = TextAlign.Center,
                    modifier = Modifier.align(Alignment.CenterHorizontally),
                )
                // オフラインのあいだは押せない（接続が戻ったら押せる：OfflineContent と同じ考え方）
                GlassButton(
                    onClick = onRetry,
                    enabled = !header.failedWhileOffline || isOnline,
                    modifier = Modifier.align(Alignment.CenterHorizontally),
                ) { Text(stringResource(R.string.action_retry)) }
            }
            is ProfileHeaderState.Shown -> {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md)) {
                    // アイコンは名前の横に出す飾りなので、TalkBack には読ませない（名前を読む）
                    AsyncImage(
                        model = header.author.photoUrl,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .size(72.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.surfaceVariant),
                    )
                    Column(modifier = Modifier.weight(1f)) {
                        Text(text = header.author.name, style = MaterialTheme.typography.titleLarge)
                        // 文字を大きくして 1 行に収まらないときは、折り返す
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md)) {
                            // 投稿数は iOS と同じく数の下に「投稿」（0 未満は 0）
                            Column {
                                Text(text = header.postsCount.coerceAtLeast(0L).toString(), style = MaterialTheme.typography.titleMedium)
                                Text(text = stringResource(R.string.profile_posts_label), style = MaterialTheme.typography.bodySmall)
                            }
                            onOpenFollowList?.let { open ->
                                FollowCount(header.followersCount, R.string.follow_followers, R.string.followers_count_a11y) {
                                    open(FollowListKind.FOLLOWERS)
                                }
                                FollowCount(header.followingCount, R.string.follow_following, R.string.following_count_a11y) {
                                    open(FollowListKind.FOLLOWING)
                                }
                            }
                        }
                    }
                }
                // 自己紹介は空白だけなら出さない（iOS も空なら出さない）
                header.bio?.takeIf { it.isNotBlank() }?.let { Text(text = it, style = MaterialTheme.typography.bodyMedium) }
            }
        }
        // フォローの状態は見出しと別に読むので、見出しが読み込み中・失敗でも出す（読み上げの名前は、読めていなければ「ユーザー」）
        if (follow != null && follow.state != FollowButtonState.Hidden) {
            FollowButton(
                state = follow.state,
                kind = FollowTargetKind.USER,
                name = (header as? ProfileHeaderState.Shown)?.author?.name ?: AuthorDisplay.FALLBACK_NAME,
                isOnline = isOnline,
                onSetFollowing = follow.onSetFollowing,
                locked = follow.locked,
            )
            if (follow.state == FollowButtonState.Unavailable) FollowLoadFailedNotice(isOnline, follow.onRetry)
            FollowOfflineNotice(isOnline)
        }
    }
}

/** 人数と種類。押すと一覧を開く（0 人でも押せる）。1 つの塊として「フォロワー 12人、一覧を開く」と読ませる。 */
@Composable
private fun FollowCount(count: Long, @StringRes label: Int, @StringRes description: Int, onClick: () -> Unit) {
    val shown = count.coerceAtLeast(0L)
    val spoken = stringResource(description, shown)
    Column(
        modifier = Modifier
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = spoken }
            .widthIn(min = 48.dp)
            .heightIn(min = 48.dp),
    ) {
        // 読み上げは塊に付けたので、中の数と種類は読ませない（二重に読ませない）
        Text(text = shown.toString(), style = MaterialTheme.typography.titleMedium, modifier = Modifier.clearAndSetSemantics {})
        Text(text = stringResource(label), style = MaterialTheme.typography.bodySmall, modifier = Modifier.clearAndSetSemantics {})
    }
}

/** 格子・リストの末尾（FeedScreen の ListFooter と同じ出し分け。再試行も同じくガラスのボタン：android-ui-ios-parity 要件 2.1）。 */
@Composable
private fun PostsFooter(state: FeedUiState, onRetry: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(DesignTokens.Spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        val error = state.error
        when {
            state.isLoadingMore -> CircularProgressIndicator()
            error != null -> {
                Text(
                    text = stringResource(if (state.failedWhileOffline) R.string.offline_title else feedErrorMessageRes(error)),
                    textAlign = TextAlign.Center,
                )
                GlassButton(onClick = onRetry) { Text(stringResource(R.string.action_retry)) }
            }
            state.reachedEnd && state.posts.isNotEmpty() ->
                Text(stringResource(R.string.feed_reached_end), style = MaterialTheme.typography.bodySmall)
        }
    }
}
