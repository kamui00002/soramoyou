// ⭐️ 投稿詳細の写真を 1 回押すと開く、全画面の写真ビューア（iOS の PostPhotoViewer.swift を写す）
package com.yoshidometoru.soramoyou.feature.detail

import android.content.Context
import android.provider.Settings
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.input.pointer.util.addPointerInputChange
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import coil3.compose.SubcomposeAsyncImage
import coil3.request.ImageRequest
import coil3.size.Size
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.ui.component.IconOnlyButton
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * 投稿の写真を 1 枚だけ、黒い背景の全画面で見せるビューア（iOS の `PostPhotoViewer`。PR-H 5b）。
 *
 * - ピンチで 1〜4 倍に拡大できる。拡大している間は指で写真をずらせる（写真の端が画面の内側へ入りこむ所までは動かさない）
 * - 等倍のとき、指 1 本で下へ引っぱると閉じる（120dp 以上、または離したときの勢いで 240dp 先まで進みそうなら。足りなければ戻る）
 * - 右上の「閉じる」と端末の戻る操作でも閉じる
 * - 複数枚の投稿でも、ここではめくらない（押した 1 枚だけを見せる＝iOS と同じ）。向きが変わって画面の大きさが変わったら等倍に戻す
 *
 * 新しい行き先（NavHost のルート）は作らず、画面の中の状態として全画面の [Dialog] で出す。Dialog は別の窓なので、
 * 裏の詳細の縦の送りと横めくりの Pager には、指の動きが一切渡らない。
 *
 * エミュレータ（API 36・2026-12-23）で確かめたこと：拡大とずらし（1 本だけ離して残りの指で動かすのも）・4 倍での細部・下引き／×／戻るで閉じる・
 * 少し引いただけでは閉じない。⚠️ 未検証：実機・TalkBack・画面の回転・指の入力が OS に取り消されたとき。
 *
 * @param image 開く写真
 * @param onDismiss 閉じる（右上の「閉じる」・戻る操作・下引き）
 */
@Composable
internal fun PostPhotoViewer(image: PostImageView, onDismiss: () -> Unit) {
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            dismissOnBackPress = true,
            // 全画面なので外側は無い。黒い余白を押して閉じてしまわない（iOS も押しても閉じない）
            dismissOnClickOutside = false,
            // 幅を端末の既定の幅にせず、画面いっぱいにする。システムバーの裏まで黒で塗る
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        HideStatusBar()
        ViewerContent(image = image, onDismiss = onDismiss)
    }
}

/** 写真に集中できるよう、上の時刻や電池の表示を隠す（iOS の statusBarHidden）。ダイアログが閉じれば窓ごと無くなるので元に戻す処理は要らない。 */
@Composable
private fun HideStatusBar() {
    val view = LocalView.current
    DisposableEffect(view) {
        val window = (view.parent as? DialogWindowProvider)?.window
        if (window != null) {
            WindowCompat.getInsetsController(window, view).apply {
                // 端から引くと一時的に出る（出したままにしない）
                systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                hide(WindowInsetsCompat.Type.statusBars())
            }
        }
        onDispose {}
    }
}

/** 入れ物（画面）と、等倍のときの写真の大きさ（どちらも px）。 */
private data class ViewerGeometry(val container: ViewerSize, val content: ViewerSize)

/**
 * ビューアが持つ、描きに使う値（拡大率・ずらし・下引き）。
 * 指の操作の途中でも毎回書き換わるので、読む側（graphicsLayer の中）だけが描き直され、画面全体は組み直されない。
 */
@Stable
private class ViewerState {
    /** 今の拡大率（1〜4。ピンチの途中の値も入る）。 */
    var scale by mutableFloatStateOf(PostPhotoViewerMath.MIN_SCALE)

    /** 今のずらし（px。拡大している間だけ 0 でない）。 */
    var pan by mutableStateOf(Offset.Zero)

    /** 等倍のときの、閉じるための引っぱりの量（px。指にそのままついてくる）。 */
    var dismiss by mutableStateOf(Offset.Zero)

    /** 戻す動きの実行中のもの（新しい指が置かれたら止める）。描きには関係しないので状態にしない。 */
    var snapBackJob: Job? = null

    /** 拡大・ずらし・引っぱりを、開いたときの状態に戻す（向きが変わったとき）。 */
    fun reset() {
        snapBackJob?.cancel()
        scale = PostPhotoViewerMath.MIN_SCALE
        pan = Offset.Zero
        dismiss = Offset.Zero
    }

    /**
     * 引っぱりを、まん中へ戻す（iOS の snapBackAnimation：応答 0.3 秒・減衰 0.85 のばね）。
     * [animated] が false（端末のアニメーションが切ってある）なら、動かさず一瞬で戻す。
     */
    fun snapBack(scope: CoroutineScope, animated: Boolean) {
        if (dismiss == Offset.Zero || snapBackJob?.isActive == true) return
        if (!animated) {
            dismiss = Offset.Zero
            return
        }
        val from = dismiss
        snapBackJob = scope.launch {
            // 応答 0.3 秒のばね＝剛性 (2π / 0.3)^2 ≒ 439（質量 1）
            animate(initialValue = 1f, targetValue = 0f, animationSpec = spring(dampingRatio = SNAP_BACK_DAMPING, stiffness = SNAP_BACK_STIFFNESS)) { value, _ ->
                dismiss = from * value
            }
            dismiss = Offset.Zero
        }
    }
}

private const val SNAP_BACK_DAMPING = 0.85f
private const val SNAP_BACK_STIFFNESS = 439f

/**
 * 端末の「アニメーション」が全部切ってあるか（開発者向けの設定のアニメーター再生時間の倍率が 0）。
 * iOS の「視差効果を減らす」に当たる。切ってあるときは、引っぱり中に縮めず、戻すときも動かさず一瞬で戻す。
 */
private fun animationsDisabled(context: Context): Boolean =
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

@Composable
private fun ViewerContent(image: PostImageView, onDismiss: () -> Unit) {
    val palette = LocalSkyPalette.current
    val state = remember { ViewerState() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val animated = remember { !animationsDisabled(context) }
    val density = LocalDensity.current
    var containerPx by remember { mutableStateOf(IntSize.Zero) }
    val aspect = remember(image) { PostPhotoViewerMath.aspectRatio(image.width, image.height) }
    val geometry = remember(containerPx, aspect) {
        val container = ViewerSize(containerPx.width.toFloat(), containerPx.height.toFloat())
        ViewerGeometry(container, PostPhotoViewerMath.fittedSize(aspect, container))
    }
    // 指の操作は長く続くブロックなので、最新の値を読めるようにしておく
    val currentGeometry = rememberUpdatedState(geometry)
    val currentOnDismiss = rememberUpdatedState(onDismiss)

    // 回転などで画面の大きさが変わったら、拡大・ずらし・引っぱりを戻す（ずらしの上限は画面の大きさで決まるので、前の向きの値のままだと位置がおかしくなる）
    LaunchedEffect(containerPx) { state.reset() }

    // 拡大しても細部が出るよう、枠の大きさに縮めず元の大きさで読む（URL だけを渡すと、Coil は等倍の枠の大きさに縮めて読む）
    val photoRequest = remember(context, image.url) {
        ImageRequest.Builder(context).data(image.url).size(Size.ORIGINAL).build()
    }
    val photoDescription = stringResource(R.string.detail_photo_description)
    Box(
        modifier = Modifier
            .fillMaxSize()
            // 背景は黒（写真だけに目が行くように）
            .background(Color.Black)
            .onSizeChanged { containerPx = it }
            // この枠全体で指を受けるので、写真の外（黒い余白）をつまんでも・引っぱっても効く
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    state.snapBackJob?.cancel()
                    val geo = currentGeometry.value
                    val pxPerDp = density.density
                    val slop = viewConfiguration.touchSlop
                    // 確定している値（ピンチ中の変化は、確定するまでこれに掛ける）。指を置いた時点の値から始め、ピンチが終わるたびに作り直す
                    var startScale = state.scale
                    var startPan = state.pan
                    var rawZoom = 1f
                    var rawPan = Offset.Zero
                    var translation = Offset.Zero
                    var pastSlop = false
                    // この操作の間に、2 本以上の指が触れたことがあるか。あれば、残った 1 本の動きで閉じない（ピンチの名残で閉じてしまわないように）
                    var sawMultiTouch = false
                    // 1 つ前の入力でピンチ中だったか（2 本以上から 1 本に減った瞬間を知るため）
                    var wasPinching = false
                    // 指の入力が OS に取り消されたか（画面が消えた・システムの身ぶりに奪われたなど）。指を離したのとは区別する
                    var canceled = false
                    val tracker = VelocityTracker()
                    tracker.addPointerInputChange(down)

                    fun modeOf(pinching: Boolean): PostPhotoViewerMath.DragMode {
                        val mode = PostPhotoViewerMath.dragMode(startScale, pinching)
                        return if (mode == PostPhotoViewerMath.DragMode.DISMISS && sawMultiTouch) PostPhotoViewerMath.DragMode.IGNORE else mode
                    }

                    do {
                        val event = awaitPointerEvent()
                        val pressedCount = event.changes.count { it.pressed }
                        val pinching = pressedCount >= 2
                        if (pinching) sawMultiTouch = true
                        // Compose は取り消しを「もう使われた（consumed）指離し」として流す。下の consume より前に見る
                        if (pressedCount == 0) canceled = event.changes.any { it.previousPressed && it.isConsumed }
                        if (wasPinching && !pinching) {
                            // ピンチが終わった：今の見た目のまま確定し、残った 1 本の指の動きは新しい拡大率で使い道を決める
                            // （iOS の onEnded と同じ。確定しないと、拡大した直後に残った指で写真を動かせない）
                            startScale = PostPhotoViewerMath.clampedScale(startScale * rawZoom)
                            startPan = if (startScale <= PostPhotoViewerMath.MIN_SCALE) Offset.Zero else clampedPan(startPan + rawPan, startScale, geo)
                            rawZoom = 1f
                            rawPan = Offset.Zero
                        }
                        wasPinching = pinching
                        val mode = modeOf(pinching)
                        event.changes.firstOrNull { it.id == down.id }?.let { tracker.addPointerInputChange(it) }

                        if (pinching) {
                            // 2 本の指：つまみ（拡大率）と、2 本の真ん中の動き（ずらし）を同じ入力の中で受ける。
                            // 指の数が 2→1 に減る回は、離れた指を数えずに残った指だけで計算するので、値が跳ねない
                            rawZoom *= event.calculateZoom()
                            if (mode == PostPhotoViewerMath.DragMode.PAN) rawPan += event.calculatePan()
                            pastSlop = true
                        } else if (pressedCount == 1) {
                            val finger = event.changes.first { it.pressed }
                            if (!pastSlop) {
                                // 触れてから少しの間は動きとして数えない（押しただけ・指のふるえで動かさない。タップを邪魔しない）
                                val moved = finger.position - down.position
                                if (moved.getDistance() > slop) {
                                    pastSlop = true
                                    translation = moved
                                    if (mode == PostPhotoViewerMath.DragMode.PAN) rawPan += moved
                                }
                            } else {
                                val delta = event.calculatePan()
                                translation += delta
                                if (mode == PostPhotoViewerMath.DragMode.PAN) rawPan += delta
                            }
                        }

                        // 描く値は、確定した値に操作の分を掛ける・足したうえで、上限・下限に収める（生の値で描かない）
                        val drawScale = PostPhotoViewerMath.clampedScale(startScale * rawZoom)
                        state.scale = drawScale
                        state.pan = clampedPan(startPan + rawPan, drawScale, geo)
                        if (mode == PostPhotoViewerMath.DragMode.DISMISS) {
                            // 等倍：写真を指にそのままついてこさせる
                            if (pastSlop) state.dismiss = translation
                        } else {
                            // 引っぱりの途中で 2 本目の指が触れた：引っぱりをやめて、写真をまん中へ戻す
                            state.snapBack(scope, animated)
                        }
                        // 動かした指の動きは使い切る（等倍の下引き・ずらし・ピンチ）
                        if (pastSlop) event.changes.forEach { if (it.positionChanged()) it.consume() }
                    } while (event.changes.any { it.pressed })

                    // 指を全部離した：拡大率とずらしを確定する
                    val newScale = PostPhotoViewerMath.clampedScale(startScale * rawZoom)
                    state.scale = newScale
                    // 等倍に戻った：ずらしも戻す（等倍では写真が画面に収まっているので、ずらす意味がない）。大きいままなら収め直す
                    state.pan = if (newScale <= PostPhotoViewerMath.MIN_SCALE) Offset.Zero else clampedPan(startPan + rawPan, newScale, geo)

                    if (modeOf(pinching = false) == PostPhotoViewerMath.DragMode.DISMISS && pastSlop) {
                        // 閉じるかどうかは、「閉じる引っぱり」として受け取った量（state.dismiss）で見る。
                        // 拡大中の写真をピンチで等倍まで戻しながら指を離したときは、ずらしだったので dismiss は 0＝閉じない
                        val translationDp = state.dismiss.y / pxPerDp
                        val velocityDp = tracker.calculateVelocity().y / pxPerDp
                        val predictedDp = PostPhotoViewerMath.predictedEndTranslation(translationDp, velocityDp)
                        if (!canceled && PostPhotoViewerMath.shouldDismiss(translationDp, predictedDp)) {
                            // 閉じる：引っぱったその位置のまま閉じる（まん中へ戻してから閉じない）
                            currentOnDismiss.value()
                        } else {
                            state.snapBack(scope, animated)
                        }
                    } else {
                        // ピンチの最中に離した・ずらしだった：引っぱりが残っていたら戻す
                        state.snapBack(scope, animated)
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        // 入れ物の大きさが分かる前（最初の 1 回の測りの前）は写真を置かない
        if (containerPx != IntSize.Zero) {
            val contentWidth = with(density) { geometry.content.width.toDp() }
            val contentHeight = with(density) { geometry.content.height.toDp() }
            Box(
                modifier = Modifier
                    .size(contentWidth, contentHeight)
                    .graphicsLayer {
                        // 下へ引っぱっている間の縮み（アニメーションを切ってある端末では縮めない）
                        val pull = if (animated) PostPhotoViewerMath.dismissDragScale(state.dismiss.y / this.density) else 1f
                        scaleX = state.scale * pull
                        scaleY = state.scale * pull
                        // 引っぱりは、ずらしとは別に足す（等倍のときだけ 0 でない）。ずらしと引っぱりは画面の長さのまま動かす（拡大の影響を受けない）
                        translationX = state.pan.x + state.dismiss.x
                        translationY = state.pan.y + state.dismiss.y
                    }
                    // TalkBack：写真を 1 つの画像としてまとめて読む
                    .semantics {
                        contentDescription = photoDescription
                        role = Role.Image
                    },
            ) {
                SubcomposeAsyncImage(
                    // 詳細と同じ URL（本体）。詳細とは読む大きさが違うので、画像は作り直す
                    model = photoRequest,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize(),
                    loading = {
                        // 黒い背景の上でも見えるよう、白いくるくるにする
                        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = Color.White)
                        }
                    },
                )
            }
        }
        // 右上の閉じる（安全領域の内側に置く。写真の上でも見えるよう、写真の札と同じ半透明の黒い丸を敷く）
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .windowInsetsPadding(WindowInsets.safeDrawing)
                .padding(top = DesignTokens.Spacing.sm, end = DesignTokens.Spacing.md)
                .background(palette.photoBadge.scrim, CircleShape),
        ) {
            IconOnlyButton(
                imageVector = CloseIcon,
                contentDescription = stringResource(R.string.action_close),
                onClick = onDismiss,
                tint = palette.photoBadge.text,
            )
        }
    }
}

/** ずらしを、写真の端が画面の内側へ入りこまない範囲に収める（[PostPhotoViewerMath.clampedOffset] の Compose 向けの包み）。 */
private fun clampedPan(offset: Offset, scale: Float, geo: ViewerGeometry): Offset {
    val clamped = PostPhotoViewerMath.clampedOffset(ViewerOffset(offset.x, offset.y), scale, geo.content, geo.container)
    return Offset(clamped.x, clamped.y)
}

/** 閉じるの × のアイコン。Material Icons の Close と同じ形（24×24 の座標）。LikeButton のハートと同じく、依存を足さずに形だけを書く。 */
private val CloseIcon: ImageVector =
    ImageVector.Builder(name = "Close", defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(
            pathData = addPathNodes("M19,6.41L17.59,5 12,10.59 6.41,5 5,6.41 10.59,12 5,17.59 6.41,19 12,13.41 17.59,19 19,17.59 13.41,12z"),
            fill = SolidColor(Color.Black),
        )
        .build()
