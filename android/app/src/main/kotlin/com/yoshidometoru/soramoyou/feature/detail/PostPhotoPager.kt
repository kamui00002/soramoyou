// ⭐️ 投稿詳細の写真を、横にめくって見る並び（点の印つき）と、押したら全画面で開く入口（iOS の HomeView `multiImageCarousel` を写す）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette

/**
 * 投稿の写真を横にめくって見る並び（iOS の `multiImageCarousel`：TabView の .page スタイル）。
 *
 * - 枠の縦横比は、写真のうち一番縦長の比に合わせる（[PostPhotoViewerMath.carouselAspectRatio]）。写真は切らずに枠の中に収める
 *   （比が混ざっていると、横長の写真は上下に背景の色の余白が出る）。比を出せる写真が 1 枚も無いときは 1:1
 * - 2 枚以上のときだけ、下に今何枚目かの点を出す（1 枚なら出さない）
 * - 写真を 1 回押すと、その 1 枚を全画面で開く（[PostPhotoViewer]）。読めない写真（URL が空）は押しても開かない
 * - 縦に送る詳細（verticalScroll）の中に置いても、縦の送りと横のめくりは別の向きなので両立する。枠の高さは比で決まり、固定しない
 *
 * 見た目は今のまま：写真の背景は surfaceVariant、角丸は 12dp。
 *
 * 全画面を開いたことの計装（iOS の `post_photo_viewer_opened`）は、Android は分析のイベントを足さないので送らない。
 *
 * エミュレータ（API 36・2026-12-23）で確かめたこと：3 枚の横めくりと点の印・比の混ざった写真の余白・押して全画面・文字 200%（1 枚の投稿）。
 * ⚠️ 未検証：実機・TalkBack・画面の回転。
 *
 * @param images 表示順に並んだ写真（空にならない）
 * @param onPhotoShown 見ている写真の番号（点の印と同じ）。最初と、めくって変わるたびに呼ぶ
 */
@Composable
internal fun PostPhotoPager(
    images: List<PostImageView>,
    modifier: Modifier = Modifier,
    onPhotoShown: (Int) -> Unit = {},
) {
    val aspect = remember(images) {
        PostPhotoViewerMath.carouselAspectRatio(images.map { PostPhotoViewerMath.aspectRatio(it.width, it.height) })
    }
    val pagerState = rememberPagerState { images.size }
    val currentOnPhotoShown by rememberUpdatedState(onPhotoShown)
    LaunchedEffect(pagerState.currentPage) { currentOnPhotoShown(pagerState.currentPage) }
    // 全画面で開いている写真の番号（開いていなければ null）。向きの変更で画面が作り直されても、同じ写真を開き直す
    var viewerIndex by rememberSaveable { mutableStateOf<Int?>(null) }
    val photoDescription = stringResource(R.string.detail_photo_description)
    val openLabel = stringResource(R.string.detail_photo_open)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(aspect)
            .clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant),
    ) {
        HorizontalPager(
            state = pagerState,
            modifier = Modifier.fillMaxSize(),
            // 1 枚のときはめくれない（端でびよんと伸びる動きも出さない）
            userScrollEnabled = images.size > 1,
        ) { page ->
            val image = images[page]
            // 読める写真か（読めない写真は背景の色だけなので、押しても開かない＝ボタンとして読み上げない）
            val readable = image.url.isNotBlank()
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    // 写真の枠全体で押しを受ける。TalkBack には「空の写真、ボタン」と読ませ、押すと何が起こるかを添える
                    .clickable(enabled = readable, onClickLabel = openLabel, role = Role.Button) {
                        viewerIndex = page
                    }
                    .semantics { contentDescription = photoDescription },
                contentAlignment = Alignment.Center,
            ) {
                // 一覧と違い、サムネイルでなく本体を読む。切らずに枠へ収める（Fit）。読み上げは外側の箱が持つので、ここでは読ませない
                AsyncImage(
                    model = image.url,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
        if (images.size > 1) {
            PageDots(
                count = images.size,
                current = pagerState.currentPage,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = DesignTokens.Spacing.sm),
            )
        }
    }

    viewerIndex?.let { index ->
        images.getOrNull(index)?.let { image ->
            PostPhotoViewer(image = image, onDismiss = { viewerIndex = null })
        }
    }
}

/**
 * 今何枚目かの点の印。写真の上に重ねるので、写真の札と同じ黒い面に、札の文字の色の点を置く。
 * 今の 1 枚は塗りつぶし、ほかは輪だけにする（色の濃さでなく形で分けるので、白い写真の上でも色の見えにくい人にも分かる）。
 *
 * TalkBack は点を 1 つずつ読まず、「2枚目、全3枚」と 1 回で読む。めくって変わったら、読み上げで知らせる。
 */
@Composable
private fun PageDots(count: Int, current: Int, modifier: Modifier = Modifier) {
    val badge = LocalSkyPalette.current.photoBadge
    val description = stringResource(R.string.detail_photo_page, current + 1, count)
    Row(
        modifier = modifier
            .background(badge.scrim, CircleShape)
            .padding(horizontal = DesignTokens.Spacing.sm, vertical = DesignTokens.Spacing.xs)
            .clearAndSetSemantics {
                contentDescription = description
                liveRegion = LiveRegionMode.Polite
            },
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.xs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        repeat(count) { index ->
            val dot = Modifier.size(8.dp).clip(CircleShape)
            Box(
                modifier = if (index == current) dot.background(badge.text) else dot.border(1.5.dp, badge.text, CircleShape),
            )
        }
    }
}
