// ⭐️ 空カメラの全画面：プレビュー・グリッド・水平線ガイド・シャッター（android-sky-camera 条件 5〜8・11・12・17）
package com.yoshidometoru.soramoyou.feature.camera

import android.hardware.display.DisplayManager
import android.view.View
import androidx.camera.compose.CameraXViewfinder
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.IconToggleButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.keepScreenOn
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.getSystemService
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.feature.detail.CloseIcon
import com.yoshidometoru.soramoyou.feature.detail.HideStatusBar
import com.yoshidometoru.soramoyou.ui.theme.CameraColors
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import kotlinx.coroutines.delay

/** 投稿の画面の上に、別の窓で重ねる。新しい行き先は足さない（写真の拡大表示と同じ）。 */
@Composable
internal fun SkyCameraScreen(viewModel: SkyCameraViewModel, state: SkyCameraUiState) {
    Dialog(
        // 撮っている間は閉じない（ViewModel の close が止める）
        onDismissRequest = viewModel::close,
        properties = DialogProperties(
            dismissOnClickOutside = false,
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        HideStatusBar()
        val displayRotation = rememberDisplayRotation(viewModel::onDisplayRotation)
        // 裏にいる間に回っていても、戻ったときの回転を渡す
        val latestRotation by rememberUpdatedState(displayRotation)
        LifecycleStartEffect(viewModel) {
            viewModel.onStart(latestRotation)
            onStopOrDispose { viewModel.onStop() }
        }
        // 真上の空を撮る姿勢は画面が下を向くので、伏せて置いたと見なされて消えてしまう
        BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black).keepScreenOn()) {
            val isPortrait = maxHeight >= maxWidth
            CameraPreview(viewModel, state, isPortrait, displayRotation, Modifier.align(Alignment.Center))
            Box(Modifier.fillMaxSize().safeDrawingPadding()) {
                TopBar(viewModel, state, Modifier.align(Alignment.TopCenter))
                Shutter(
                    enabled = state.canShoot,
                    isCapturing = state.isCapturing,
                    onClick = viewModel::shoot,
                    // 横長の画面では、映像に重なりにくい右の端に置く
                    modifier = Modifier
                        .align(if (isPortrait) Alignment.BottomCenter else Alignment.CenterEnd)
                        .padding(DesignTokens.Spacing.lg),
                )
            }
        }
        state.failure?.let { FailureDialog(it, onClose = viewModel::close) }
    }
}

/** 撮れる写真と同じ 4:3 の枠。映像を切らずに全部見せるので、グリッドの線は写真の 3 等分と重なる。 */
@Composable
private fun CameraPreview(
    viewModel: SkyCameraViewModel,
    state: SkyCameraUiState,
    isPortrait: Boolean,
    displayRotation: Int,
    modifier: Modifier,
) {
    val request by viewModel.surfaceRequest.collectAsStateWithLifecycle()
    var focusPoint by remember { mutableStateOf<Offset?>(null) }
    LaunchedEffect(focusPoint) {
        delay(FOCUS_MARK_MILLIS)
        focusPoint = null
    }
    Box(modifier.aspectRatio(if (isPortrait) 3f / 4f else 4f / 3f)) {
        request?.let {
            CameraXViewfinder(
                surfaceRequest = it,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Fit,
                isTapToFocusEnabled = true,
                onTapToFocus = { point, _ -> focusPoint = point },
                isPinchToZoomEnabled = true,
            )
        }
        if (state.settings.grid) GridOverlay()
        if (state.settings.horizon && viewModel.tilt.isAvailable) HorizonGuide(viewModel.tilt, displayRotation)
        focusPoint?.let { point ->
            Canvas(Modifier.fillMaxSize()) {
                drawCircle(CameraColors.active, radius = FOCUS_MARK_RADIUS.toPx(), center = point, style = Stroke(LINE_BOLD.toPx()))
            }
        }
    }
}

/** 3 等分の線。 */
@Composable
private fun GridOverlay() {
    Canvas(Modifier.fillMaxSize()) {
        for (i in 1..2) {
            val x = size.width * i / 3
            val y = size.height * i / 3
            drawOutlinedLine(CameraColors.guide, Offset(x, 0f), Offset(x, size.height), LINE)
            drawOutlinedLine(CameraColors.guide, Offset(0f, y), Offset(size.width, y), LINE)
        }
    }
}

/**
 * 水平線ガイド。傾きは 1 秒に約 30 回変わるので、値は描くところ（Canvas の中）でだけ読む。
 * 組み立てで読むと画面全体が作り直され、ボタンが効きにくくなる（iOS で起きた）。
 */
@Composable
private fun HorizonGuide(tilt: TiltSource, displayRotation: Int) {
    val latest = tilt.reading.collectAsStateWithLifecycle()
    Canvas(Modifier.fillMaxSize()) {
        // 空の真上を向けて傾きが求まらない間は、うその線を出さない
        val reading = latest.value?.takeIf { it.isReliable } ?: return@Canvas
        val angles = HorizonMath.guideAngles(reading, displayRotation)
        drawGuideLine(angles.reference, CameraColors.guide, LINE)
        drawGuideLine(
            angles.moving,
            if (reading.isLevel) CameraColors.level else CameraColors.horizon,
            if (reading.isLevel) LINE_BOLD else LINE,
        )
    }
}

private fun DrawScope.drawGuideLine(degrees: Double, color: Color, width: Dp) = rotate(degrees.toFloat()) {
    val half = size.minDimension * GUIDE_LENGTH / 2
    drawOutlinedLine(color, Offset(center.x - half, center.y), Offset(center.x + half, center.y), width)
}

/** 白く飛んだ空の上でも見えるように、少し太い黒を敷いてから線を引く。 */
private fun DrawScope.drawOutlinedLine(color: Color, start: Offset, end: Offset, width: Dp) {
    drawLine(CameraColors.lineShadow, start, end, (width + LINE_BOLD).toPx())
    drawLine(color, start, end, width.toPx())
}

@Composable
private fun TopBar(viewModel: SkyCameraViewModel, state: SkyCameraUiState, modifier: Modifier) {
    Row(
        modifier = modifier.fillMaxWidth().padding(DesignTokens.Spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(DesignTokens.Spacing.sm),
    ) {
        val colors = IconButtonDefaults.iconButtonColors(containerColor = CameraColors.buttonScrim, contentColor = Color.White)
        IconButton(onClick = viewModel::close, enabled = !state.isCapturing, colors = colors) {
            Icon(CloseIcon, stringResource(R.string.camera_close))
        }
        Spacer(Modifier.weight(1f))
        Toggle(GridIcon, stringResource(R.string.camera_grid), state.settings.grid, viewModel::toggleGrid)
        if (viewModel.tilt.isAvailable) {
            Toggle(HorizonIcon, stringResource(R.string.camera_horizon), state.settings.horizon, viewModel::toggleHorizon)
        }
        if (state.hasFlash) {
            val flash = state.settings.flash
            IconButton(onClick = viewModel::nextFlash, colors = colors) {
                Icon(
                    flash.icon,
                    stringResource(flash.label),
                    tint = if (flash == FlashMode.OFF) Color.White else CameraColors.active,
                )
            }
        }
    }
}

@Composable
private fun Toggle(icon: ImageVector, label: String, isOn: Boolean, onToggle: () -> Unit) {
    IconToggleButton(
        checked = isOn,
        onCheckedChange = { onToggle() },
        colors = IconButtonDefaults.iconToggleButtonColors(
            containerColor = CameraColors.buttonScrim,
            contentColor = Color.White,
            checkedContainerColor = CameraColors.buttonScrim,
            checkedContentColor = CameraColors.active,
        ),
    ) {
        Icon(icon, label)
    }
}

@Composable
private fun Shutter(enabled: Boolean, isCapturing: Boolean, onClick: () -> Unit, modifier: Modifier) {
    val label = stringResource(R.string.camera_shutter)
    Box(
        modifier = modifier
            .size(SHUTTER_SIZE)
            .alpha(if (enabled) 1f else DISABLED_ALPHA)
            .clip(CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label }
            .border(DesignTokens.Spacing.xs, Color.White, CircleShape)
            .padding(DesignTokens.Spacing.sm)
            .background(Color.White, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        if (isCapturing) CircularProgressIndicator(color = Color.Black)
    }
}

@Composable
private fun FailureDialog(failure: CameraFailure, onClose: () -> Unit) {
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.camera_error_title)) },
        text = { Text(stringResource(failure.message), Modifier.verticalScroll(rememberScrollState())) },
        confirmButton = { TextButton(onClick = onClose) { Text(stringResource(R.string.action_close)) } },
    )
}

/**
 * 画面の回転（`Display.getRotation()`）。横から逆の横へ一気に回すと、画面の大きさが変わらず作り直しも起きないので、
 * 端末の知らせで読み直す。変わったら [onChange] にも渡す。
 */
@Composable
private fun rememberDisplayRotation(onChange: (Int) -> Unit): Int {
    val view = LocalView.current
    var rotation by remember(view) { mutableIntStateOf(view.rotation()) }
    DisposableEffect(view) {
        val manager = view.context.getSystemService<DisplayManager>()
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) = Unit
            override fun onDisplayRemoved(displayId: Int) = Unit
            override fun onDisplayChanged(displayId: Int) {
                if (view.rotation() == rotation) return
                rotation = view.rotation()
                onChange(rotation)
            }
        }
        manager?.registerDisplayListener(listener, null)
        onDispose { manager?.unregisterDisplayListener(listener) }
    }
    return rotation
}

/** 窓にまだ付いていない間は、ふつうの向き（0）とみなす。 */
private fun View.rotation(): Int = display?.rotation ?: 0

private val LINE = 1.dp
private val LINE_BOLD = 2.dp
private val SHUTTER_SIZE = 76.dp
private val FOCUS_MARK_RADIUS = 32.dp
private const val FOCUS_MARK_MILLIS = 1_000L
private const val DISABLED_ALPHA = 0.4f

/** ガイドの線の長さ（枠の短い辺に対する割合）。回しても枠からはみ出さない。 */
private const val GUIDE_LENGTH = 0.6f
