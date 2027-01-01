// ⭐️ 投稿詳細の画面：全ての画像・キャプション・ハッシュタグ・投稿者・日時・時間帯・空の種類・投稿の曲・いいね・自分の投稿の削除・他人の投稿の通報とブロック（タスク 10.2・18.4・24・29.2・要件 5.1・5.2・5.4・5.5・9.1・10.11・11.1〜11.4・11.6・11.7・16.1・16.2）（android-ui-ios-parity タスク 11.2・要件 2.1・2.6・5.1・5.2・8.3・8.4）（曲 PR 8）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark
import com.yoshidometoru.soramoyou.feature.feed.feedErrorMessageRes
import com.yoshidometoru.soramoyou.feature.moderation.ModerationAction
import com.yoshidometoru.soramoyou.feature.moderation.ModerationDialogs
import com.yoshidometoru.soramoyou.feature.moderation.ModerationHandlers
import com.yoshidometoru.soramoyou.feature.moderation.ModerationMenuButton
import com.yoshidometoru.soramoyou.feature.moderation.ModerationSendingNotice
import com.yoshidometoru.soramoyou.feature.moderation.ModerationUiState
import com.yoshidometoru.soramoyou.ui.component.ButtonLook
import com.yoshidometoru.soramoyou.ui.component.EmptyContent
import com.yoshidometoru.soramoyou.ui.component.ErrorContent
import com.yoshidometoru.soramoyou.ui.component.GlassButton
import com.yoshidometoru.soramoyou.ui.component.LikeButton
import com.yoshidometoru.soramoyou.ui.component.LoadingContent
import com.yoshidometoru.soramoyou.ui.component.OfflineContent
import com.yoshidometoru.soramoyou.ui.component.PostActionRow
import com.yoshidometoru.soramoyou.ui.component.glassSurface
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette
import java.time.ZoneId

/**
 * 投稿詳細の画面。上に戻るボタン、その下に [state] に応じた表示を出す。
 * 投稿者名・アイコンを押すと、その投稿者のプロフィールへ遷移する（[onOpenAuthor]。要件 5.3・タスク 15.2）。
 *
 * ⚠️ この画面そのもの（Compose の描画・画像の読み込み）は、実機・エミュレータで未検証。
 *
 * 自分の投稿で、削除の書き込みが有効なビルドだけ、戻るの右に「削除」を出す（[deleteState]。タスク 24）。押すと iOS と同じ文言で確認を求め、
 * 失敗したら iOS と同じ見出しのダイアログで理由を出す（HomeView.swift:774-791）。削除中・オフラインの間は押せず、その旨を出す。
 *
 * @param isOnline 接続の有無。オフラインで失敗した後の表示（OfflineContent）が、接続の回復で再試行を押せるようにするのに使う。
 *   削除のボタンも、オフラインの間は押せなくする。
 * @param likes いいねの表示（いいね済み・押した結果の数・押せるか）。
 * @param deleteState 自分の投稿の削除の状態。
 * @param moderation 通報・ブロックの状態（ダイアログと、送っている間の案内を出す。ブロックできたら画面の外が詳細を閉じる）。
 * @param moderationActions 表示している投稿に出す通報・ブロックの操作。他人の投稿を表示できたときだけ空でない（要件 11.7）。
 *   戻るの右に「…」のメニューで出す（iOS の ellipsis.circle の Menu）。
 * @param moderationHandlers 通報・ブロックの操作の入口。
 * @param music 投稿に付いた曲のボタンの状態（曲 PR 8）。[MusicUiState.None] ならボタンを出さない。
 * @param onToggleMusic 曲のボタンを押した（止まっていれば鳴らし、鳴っていれば止める）。
 * @param onOpenTag ハッシュタグのタグ詳細を開く（`#` を含まないタグを渡す）。ハッシュタグの 1 つずつが押せる（iOS: HashtagChipRow.swift）。
 * @param bookmark いいねの隣に出す 🔖。null なら出さない。
 * @param comments コメント（いいねの横の件数・カードの下の欄・ダイアログ）。null なら出さない。
 * @param photoExport 写真の保存と共有（「…」の項目・進み具合・ダイアログ）。null なら出さない。
 */
@Composable
fun PostDetailScreen(
    state: PostDetailUiState,
    authors: Map<Uid, AuthorDisplay>,
    isOnline: Boolean,
    likes: LikeDisplay,
    deleteState: PostDeleteUiState,
    music: MusicUiState,
    onRetry: () -> Unit,
    onToggleLike: () -> Unit,
    onToggleMusic: () -> Unit,
    onBack: () -> Unit,
    onOpenAuthor: (Uid) -> Unit,
    onRequestDelete: () -> Unit,
    onConfirmDelete: () -> Unit,
    onCancelDelete: () -> Unit,
    onDismissDeleteError: () -> Unit,
    moderation: ModerationUiState,
    moderationActions: Set<ModerationAction>,
    moderationHandlers: ModerationHandlers,
    modifier: Modifier = Modifier,
    onOpenTag: (String) -> Unit = {},
    bookmark: PostBookmark? = null,
    comments: PostCommentsSlot? = null,
    photoExport: PostPhotoExportSlot? = null,
) {
    // コメントの入力欄をキーボードに隠さない。下の余白のうちナビゲーションバーの分は画面の外が空けているので、二重にしない
    val keyboardPadding = if (comments == null) {
        Modifier
    } else {
        Modifier
            .consumeWindowInsets(WindowInsets.navigationBars.only(WindowInsetsSides.Bottom))
            .imePadding()
    }
    Column(modifier = modifier.fillMaxSize().then(keyboardPadding)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = DesignTokens.Spacing.sm),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // 戻るは文字のボタン（アイコンの部品は依存に無い：8.3 の設定への入口と同じ理由）。端末の戻る操作でも戻れる
            TextButton(onClick = onBack) {
                Text(stringResource(R.string.action_back))
            }
            Spacer(modifier = Modifier.weight(1f))
            // 削除も文字のボタン（iOS は「…」のメニューの「投稿を削除」。Android はメニューの部品を使わずに直接出す）
            if (deleteState.available) {
                TextButton(onClick = onRequestDelete, enabled = isOnline && !deleteState.deleting && !deleteState.deleted) {
                    Text(stringResource(R.string.action_delete), color = MaterialTheme.colorScheme.error)
                }
            }
            // 写真の保存と共有（どの投稿でも）と、他人の投稿の通報・ブロック（自分の投稿では moderationActions が空なので出ない）
            (state as? PostDetailUiState.Loaded)?.post?.let { post ->
                ModerationMenuButton(
                    actions = moderationActions,
                    isOnline = isOnline,
                    sending = moderation.sending,
                    onReport = { moderationHandlers.onRequestReport(post) },
                    onBlock = { moderationHandlers.onRequestBlock(post) },
                    leadingItems = photoExport?.menuItems,
                )
            }
        }
        DeleteNotice(deleteState, isOnline)
        // 通報・ブロックを送っている間の案内（要件 16.2）。削除中の案内と同じ位置・同じ形（削除と通報・ブロックは同じ投稿に同時に出ない）
        ModerationSendingNotice(moderation, modifier = Modifier.padding(horizontal = DesignTokens.Spacing.lg))
        photoExport?.progress?.invoke()
        // 状態の表示の再試行は、ガラスのボタンで出す（android-ui-ios-parity 要件 2.1。文言と読み上げは同じ）
        when (state) {
            PostDetailUiState.Loading -> LoadingContent()
            PostDetailUiState.Unavailable -> EmptyContent(message = stringResource(R.string.detail_unavailable))
            is PostDetailUiState.Failed ->
                if (state.failedWhileOffline) {
                    OfflineContent(isOnline = isOnline, onRetry = onRetry, buttonLook = ButtonLook.GLASS)
                } else {
                    ErrorContent(
                        onRetry = onRetry,
                        message = stringResource(feedErrorMessageRes(state.error)),
                        buttonLook = ButtonLook.GLASS,
                    )
                }
            is PostDetailUiState.Loaded -> PostDetail(
                state.post,
                authors[state.post.userId],
                likes,
                music,
                onToggleLike = onToggleLike,
                onToggleMusic = onToggleMusic,
                onOpenAuthor = { onOpenAuthor(state.post.userId) },
                onOpenTag = onOpenTag,
                bookmark = bookmark,
                comments = comments,
                onPhotoShown = photoExport?.onPhotoShown ?: {},
            )
        }
    }
    DeleteDialogs(deleteState, onConfirm = onConfirmDelete, onCancel = onCancelDelete, onDismissError = onDismissDeleteError)
    ModerationDialogs(moderation, moderationHandlers)
    bookmark?.notice?.invoke()
    comments?.overlay?.invoke()
    photoExport?.overlay?.invoke()
}

/**
 * 削除中・オフラインの案内と、確認・失敗のダイアログ。削除を出していない投稿では何も出さない
 * （失敗のダイアログは削除を出した後にしか起きないので、出していない投稿で出ることはない）。
 */
@Composable
private fun DeleteNotice(state: PostDeleteUiState, isOnline: Boolean) {
    if (!state.available) return
    val notice = when {
        state.deleting -> R.string.detail_deleting
        !isOnline && !state.deleted -> R.string.detail_delete_offline
        else -> null
    }
    notice?.let {
        Text(
            text = stringResource(it),
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.lg),
        )
    }
}

/** 削除の確認と、削除の失敗のダイアログ。ダイアログは不透明のまま（ガラスにしない。android-ui-ios-parity 要件 2.6）。 */
@Composable
private fun DeleteDialogs(state: PostDeleteUiState, onConfirm: () -> Unit, onCancel: () -> Unit, onDismissError: () -> Unit) {
    if (state.confirming) {
        // 外を押す・戻る操作はキャンセルと同じ（iOS の alert の「キャンセル」）
        AlertDialog(
            onDismissRequest = onCancel,
            title = { Text(stringResource(R.string.detail_delete_confirm_title)) },
            text = { Text(stringResource(R.string.detail_delete_confirm_message)) },
            confirmButton = {
                TextButton(onClick = onConfirm) {
                    Text(stringResource(R.string.action_delete), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = onCancel) { Text(stringResource(R.string.action_cancel)) } },
        )
    }
    state.error?.let { error ->
        // 理由の文言はフィードの取得の失敗と同じ対応（通信・権限・その他）。iOS は error.userFriendlyMessage
        AlertDialog(
            onDismissRequest = onDismissError,
            title = { Text(stringResource(R.string.detail_delete_failed_title)) },
            text = { Text(stringResource(feedErrorMessageRes(error))) },
            confirmButton = { TextButton(onClick = onDismissError) { Text(stringResource(R.string.action_ok)) } },
        )
    }
}

/**
 * 表示できる投稿の中身。縦に送って全てを見られるようにする（高さを固定しない：要件 16.6）。
 *
 * 投稿者からいいねまでを、カードのガラス（色の一式の glass の card・角丸 20dp）で包む（android-ui-ios-parity 要件 2.1・5.1・5.2）。
 * - 余白：カードの外は md（16dp）、カードの内側は cardPadding（16dp）、中の要素の間は md（16dp。作業の前は 12dp）
 * - ガラスの面は修飾子だけで描くので、意味の節が増えず、押せる塊（投稿者の行）と読み上げの順は今のまま（要件 6.3）
 * - 写真はカードの中身として、ガラスの面より手前に描かれる。半透明の面を写真に重ねない（要件 8.4）。
 *   写真は横にめくる並び（PostPhotoPager）に変えた。背景と角丸 12dp は今のまま（要件 8.3。角丸 12dp はトークンに無い外した値として設計書の表にある）
 */
@Composable
private fun PostDetail(
    post: PostView,
    author: AuthorDisplay?,
    likes: LikeDisplay,
    music: MusicUiState,
    onToggleLike: () -> Unit,
    onToggleMusic: () -> Unit,
    onOpenAuthor: () -> Unit,
    onOpenTag: (String) -> Unit,
    bookmark: PostBookmark?,
    comments: PostCommentsSlot?,
    onPhotoShown: (Int) -> Unit,
) {
    val zone = ZoneId.systemDefault()
    // 縦に送る面は画面いっぱい。カードはその中で、外の余白の内側に置く（カードの高さは中身の量で決まる）
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(DesignTokens.Spacing.md),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .glassSurface(LocalSkyPalette.current.glass.card)
                .padding(DesignTokens.Spacing.cardPadding),
            verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.md),
        ) {
            // 投稿者（author が null なら読み込み中なので名前を出さない）。アイコンは名前の横に出す飾りなので TalkBack には読ませない。
            // 名前とアイコンの行ごと押せる（要件 5.3。clickable はボタンの役割を TalkBack に伝え、名前を読む）
            Row(
                modifier = Modifier.clickable(onClick = onOpenAuthor),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
            ) {
                AsyncImage(
                    model = author?.photoUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .size(40.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                )
                Text(text = author?.name.orEmpty(), style = MaterialTheme.typography.titleMedium)
            }
            // 全ての画像を表示順に（images は order の昇順に並んでいる）、横にめくって見る。1 回押すと全画面で開く。
            // 一覧と違い、サムネイルでなく本体を読む。縦に送るこの画面の中でも、縦の送りと横のめくりは両立する
            PostPhotoPager(images = post.images, onPhotoShown = onPhotoShown)
            post.caption?.let { Text(text = it, style = MaterialTheme.typography.bodyLarge) }
            // ハッシュタグは # を外して保存されている（設計書：ハッシュタグ）ので、表示で付ける
            // 1 つずつ押せる（押すとそのタグの詳細へ。空のタグは行き先の側が開かない）。折り返して全部出す（文字を大きくしても切れない）
            post.hashtags?.takeIf { it.isNotEmpty() }?.let { tags ->
                FlowRow(horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm)) {
                    tags.forEach { tag -> HashtagChip(tag = tag, onClick = { onOpenTag(tag) }) }
                }
            }
            // 空の種類・時間帯は iOS と同じ表示名（:contract の displayName。UiStringsTest が iOS と一致を確かめている）
            post.skyType?.let { Text(text = it.displayName, style = MaterialTheme.typography.bodyMedium) }
            post.timeOfDay?.let { Text(text = it.displayName, style = MaterialTheme.typography.bodyMedium) }
            post.capturedAt?.let {
                Text(text = stringResource(R.string.detail_captured_at, detailDateText(it, zone)), style = MaterialTheme.typography.bodySmall)
            }
            post.createdAt?.let {
                Text(text = stringResource(R.string.detail_posted_at, detailDateText(it, zone)), style = MaterialTheme.typography.bodySmall)
            }
            // 投稿に付いた曲（iOS と同じく、いいねの行のすぐ上）。曲なし・取り下げ済み・引けなかった投稿では何も描かない
            MusicButton(music, onClick = onToggleMusic)
            val likeButton: @Composable () -> Unit = {
                LikeButton(
                    isLiked = post.postId in likes.liked,
                    count = likes.countOf(post),
                    enabled = likes.canLike,
                    onClick = onToggleLike,
                )
            }
            if (bookmark == null && comments == null) {
                likeButton()
            } else {
                // 並びは iOS と同じ：いいね → コメントの件数 → 🔖
                PostActionRow {
                    likeButton()
                    comments?.count?.invoke()
                    bookmark?.button?.invoke(post)
                }
            }
        }
        // コメントの欄は、投稿のカードとは別の面にする。ガラスの面はここから渡す（ガラスの部品を参照できるのは、このファイルのような画面だけ）
        comments?.section?.invoke(
            Modifier
                .padding(top = DesignTokens.Spacing.md)
                .fillMaxWidth()
                .glassSurface(LocalSkyPalette.current.glass.card),
        )
    }
}

/**
 * ハッシュタグ 1 つ（`#` を付けて出す。保存されたままの文字で、変えない）。押すとそのタグの詳細を開く。
 * 押せる範囲は縦横とも 48dp 以上。長いタグは折り返す。TalkBack は「#タグ、ボタン」と読む。
 */
@Composable
private fun HashtagChip(tag: String, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .defaultMinSize(minWidth = 48.dp, minHeight = 48.dp)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.CenterStart,
    ) {
        Text(text = "#$tag", color = MaterialTheme.colorScheme.primary)
    }
}

/**
 * 投稿に付いた曲のボタン「♪ 曲名 ▶」と、失敗したときの文（曲 PR 8。iOS の PostMusicButton を写す）。[state] が None なら何も描かない
 * （並びの間も空けない）。
 *
 * - 面はガラスのボタン（[GlassButton]。押せる大きさと読み上げの役割は Material 3 の Button のまま）。右端の印は、止まっている・失敗は ▶、
 *   用意している間はくるくる、鳴っている間は ❚❚。印の幅をそろえて、切り替わっても曲名が動かないようにする。
 *   記号は文字で描く（アイコンの部品は依存に無い）。▶ は絵文字の形にならないよう、文字の形を選ぶ印（U+FE0E）を付ける。
 * - TalkBack は中の ♪・曲名・印を別々に読まず、「曲 あさやけ を再生」（鳴っている・用意している間は「を停止」）と読む。
 *   用意している間は「読み込み中」を状態として添える（くるくるは目でしか分からないため。iOS の accessibilityValue と同じ）。
 * - 失敗の文は、出たときに TalkBack が読み上げる（iOS は 3 秒で消える文を読み上げで伝える。Android は押し直すまで残す）。
 */
@Composable
private fun MusicButton(state: MusicUiState, onClick: () -> Unit) {
    val title = when (state) {
        MusicUiState.None -> return
        is MusicUiState.Ready -> state.title
        is MusicUiState.Loading -> state.title
        is MusicUiState.Playing -> state.title
        is MusicUiState.Failed -> state.title
    }
    val stoppable = state is MusicUiState.Loading || state is MusicUiState.Playing
    val label = stringResource(if (stoppable) R.string.music_action_stop else R.string.music_action_play, title)
    val loadingText = stringResource(R.string.music_state_loading)
    // 印の枠は文字の大きさに合わせて伸び縮みさせる（固定の dp だと、文字を大きくしたときに記号だけ枠からはみ出す。iOS の @ScaledMetric と同じ狙い）
    val iconSide = with(LocalDensity.current) { MUSIC_STATE_ICON_SIDE.toDp() }
    Column(verticalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs)) {
        GlassButton(
            onClick = onClick,
            modifier = Modifier.semantics {
                contentDescription = label
                if (state is MusicUiState.Loading) stateDescription = loadingText
            },
        ) {
            // 中の文字は読み上げに出さない（ボタンの説明 1 つにまとめて読む）
            Row(
                modifier = Modifier.clearAndSetSemantics {},
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
            ) {
                Text(text = "♪", style = MaterialTheme.typography.titleSmall)
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Box(modifier = Modifier.size(iconSide), contentAlignment = Alignment.Center) {
                    when (state) {
                        is MusicUiState.Loading -> CircularProgressIndicator(
                            modifier = Modifier.size(iconSide),
                            color = LocalContentColor.current,
                            strokeWidth = 2.dp,
                        )
                        is MusicUiState.Playing -> Text(text = "❚❚", style = MaterialTheme.typography.labelMedium)
                        else -> Text(text = "▶︎", style = MaterialTheme.typography.labelMedium)
                    }
                }
            }
        }
        if (state is MusicUiState.Failed) {
            Text(
                text = stringResource(R.string.music_load_failed),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
    }
}

/** 曲のボタンの右端の印（▶・くるくる・❚❚）の枠の一辺。既定の文字の大きさで iOS と同じ 18。文字の大きさの設定に合わせて伸び縮みする。 */
private val MUSIC_STATE_ICON_SIDE = 18.sp
