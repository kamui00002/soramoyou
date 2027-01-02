// ⭐️ 空カメラの状態：開く・撮る・写真アプリに残す・投稿の画面へ渡す（android-sky-camera 条件 3・5〜13）
package com.yoshidometoru.soramoyou.feature.camera

import androidx.lifecycle.ViewModel
import com.yoshidometoru.soramoyou.data.camera.CapturedPhoto
import com.yoshidometoru.soramoyou.data.camera.CapturedPhotoFolder
import com.yoshidometoru.soramoyou.data.photoexport.PhotoAlbum
import com.yoshidometoru.soramoyou.platform.AnalyticsFacade
import com.yoshidometoru.soramoyou.platform.CameraEventParam
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.io.File
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.round
import kotlin.math.roundToLong
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 投稿の画面と同じ寿命で持つ（画面の回転で作り直しても、撮っている 1 枚を失わない）。全部メインスレッドから呼ぶ。
 *
 * - カメラと傾きは、画面が見えている間だけ動かす。ただし撮っている間に裏へ回ったら、撮り終わってから閉じる
 * - 撮ったら、写真アプリに残し、投稿の画面へ渡し終えるまでが 1 回の撮影（[SkyCameraUiState.isCapturing]）
 *
 * @param album 写真アプリのアルバム。残さない端末（Android 9 以下）では null。
 * @param waitMillis ほかのアプリがカメラを使っているときに、あきらめるまでの待ち。
 */
class SkyCameraViewModel(
    private val device: SkyCameraDevice,
    val tilt: TiltSource,
    private val settingsStore: CameraSettingsStore,
    private val folder: CapturedPhotoFolder,
    private val album: PhotoAlbum?,
    private val analytics: AnalyticsFacade,
    private val scope: CoroutineScope,
    private val io: CoroutineDispatcher,
    private val now: () -> Instant = Instant::now,
    private val waitMillis: Long = 3_000L,
) : ViewModel(scope) {

    private val mutableState = MutableStateFlow(SkyCameraUiState())
    val state: StateFlow<SkyCameraUiState> = mutableState.asStateFlow()

    val surfaceRequest get() = device.surfaceRequest

    /** 画面が見えている。 */
    private var isStarted = false
    private var openJob: Job? = null

    /** 開き直したときに戻す拡大率（画面の回転や、裏から戻ったとき）。 */
    private var zoomRatio = 1f

    /** 撮る向き。空の真上を向けると傾きが求まらないので、最後に求まった構えを覚えておく。 */
    private var captureRotation = 0

    init {
        scope.launch {
            device.status.collectLatest { status ->
                mutableState.update { it.copy(isReady = status == DeviceStatus.OPEN) }
                when (status) {
                    DeviceStatus.WAITING -> {
                        delay(waitMillis)
                        onDeviceLost()
                    }
                    DeviceStatus.BROKEN -> onDeviceLost()
                    else -> Unit
                }
            }
        }
        scope.launch {
            tilt.reading.collect { captureRotation = HorizonMath.captureRotation(captureRotation, it) }
        }
    }

    /** 許可があるので、カメラの画面を出す。 */
    fun show() {
        if (mutableState.value.isShown) return
        zoomRatio = 1f
        mutableState.value = SkyCameraUiState(isShown = true, settings = settingsStore.load())
        logOpened(CameraEventParam.AUTHORIZATION_AUTHORIZED)
    }

    /** 許可が無いので、カメラの画面を出せなかった。 */
    fun onPermissionDenied() = logOpened(CameraEventParam.AUTHORIZATION_DENIED)

    /** カメラの画面が見えた。[displayRotation] は画面の回転（`Display.getRotation()`）。 */
    fun onStart(displayRotation: Int) {
        if (isStarted || !mutableState.value.isShown) return
        isStarted = true
        captureRotation = displayRotation
        tilt.start()
        // 撮っている間に裏へ回って戻ったときは、開いたままのカメラを使い続ける
        if (!mutableState.value.isCapturing && mutableState.value.failure == null) openDevice()
    }

    /** カメラの画面が見えなくなった（閉じた・裏に回った・作り直す）。 */
    fun onStop() {
        if (!isStarted) return
        isStarted = false
        tilt.stop()
        if (!mutableState.value.isCapturing) closeDevice()
    }

    fun onDisplayRotation(rotation: Int) {
        // 傾きを測れる端末では、構えのほうを使う
        if (!tilt.isAvailable) captureRotation = rotation
        device.onDisplayRotation(rotation)
    }

    private fun openDevice() {
        openJob?.cancel()
        openJob = scope.launch {
            try {
                val hasFlash = device.open(zoomRatio)
                mutableState.update { it.copy(hasFlash = hasFlash) }
            } catch (e: CameraException) {
                fail(e.failure)
            }
        }
    }

    private fun closeDevice() {
        openJob?.cancel()
        zoomRatio = device.zoomRatio
        device.close()
    }

    private fun onDeviceLost() {
        // 撮っている間に失ったときは、撮影の失敗として知らせる
        if (isStarted && !mutableState.value.isCapturing) fail(CameraFailure.DEVICE_UNAVAILABLE)
    }

    private fun fail(failure: CameraFailure) {
        if (mutableState.value.failure != null) return
        mutableState.update { it.copy(failure = failure, isCapturing = false) }
        analytics.logEvent(EventName.CAMERA_ERROR, mapOf(CameraEventParam.REASON to ParamValue.S(failure.reason)))
    }

    /** ×・戻る・失敗の「閉じる」。撮っている間は閉じない。 */
    fun close() {
        if (mutableState.value.isCapturing) return
        hide()
    }

    private fun hide() {
        onStop()
        closeDevice()
        mutableState.value = SkyCameraUiState()
    }

    fun toggleGrid() = changeSettings { it.copy(grid = !it.grid) }

    fun toggleHorizon() = changeSettings { it.copy(horizon = !it.horizon) }

    fun nextFlash() = changeSettings { it.copy(flash = it.flash.next) }

    private fun changeSettings(change: (CameraSettings) -> CameraSettings) {
        val settings = change(mutableState.value.settings)
        mutableState.update { it.copy(settings = settings) }
        settingsStore.save(settings)
    }

    /** シャッター。準備ができていない・撮っている間は何もしない。 */
    fun shoot() {
        val before = mutableState.value
        if (!before.canShoot) return
        mutableState.update { it.copy(isCapturing = true) }
        val reading = tilt.reading.value
        captureRotation = HorizonMath.captureRotation(captureRotation, reading)
        val flash = if (before.hasFlash) before.settings.flash else FlashMode.OFF
        val shot = Shot(before.settings, flash, reading, device.zoomRatio, now())
        scope.launch {
            val photo = takePhoto(shot)
            if (photo == null) {
                fail(CameraFailure.CAPTURE_FAILED)
            } else {
                analytics.logEvent(EventName.CAMERA_CAPTURE, shot.toParams(photo))
                mutableState.update { it.copy(captured = photo) }
            }
            if (!isStarted) closeDevice()
        }
    }

    private suspend fun takePhoto(shot: Shot): CapturedPhoto? {
        var file: File? = null
        var taken: CapturedPhoto? = null
        try {
            file = withContext(io) { folder.newFile() }
            device.capture(file, captureRotation, shot.flash)
            val saved = withContext(io) { saveToAlbum(file) }
            taken = CapturedPhoto(file, shot.at, saved)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // 端末のカメラが思わぬ例外を投げても、アプリを落とさず撮影の失敗として知らせる
            return null
        } finally {
            if (taken == null) file?.delete()
        }
        return taken
    }

    /** 写真アプリに残す。残せなくても撮影は成功のまま。残さない端末では null。 */
    private fun saveToAlbum(file: File): Boolean? {
        if (album == null) return null
        return try {
            val pending = album.create()
            try {
                pending.write(file.readBytes())
                pending.publish()
            } catch (e: Exception) {
                pending.discard()
                throw e
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    /** 撮った写真を投稿の画面へ渡し終えた。 */
    fun onHandedOver() {
        if (mutableState.value.captured != null) hide()
    }

    override fun onCleared() {
        tilt.stop()
        device.close()
    }

    private fun logOpened(authorization: String) =
        analytics.logEvent(EventName.CAMERA_OPENED, mapOf(CameraEventParam.AUTHORIZATION to ParamValue.S(authorization)))

    /** シャッターを押した時の様子。 */
    private class Shot(
        val settings: CameraSettings,
        val flash: FlashMode,
        val reading: HorizonReading?,
        val zoomRatio: Float,
        val at: Instant,
    )

    /** `camera_capture` の項目。Android に無い機能の項目は送らない。 */
    private fun Shot.toParams(photo: CapturedPhoto): Map<String, ParamValue> = mapOf(
        CameraEventParam.GRID_ENABLED to ParamValue.B(settings.grid),
        CameraEventParam.HORIZON_ENABLED to ParamValue.B(settings.horizon && tilt.isAvailable),
        CameraEventParam.IS_LEVEL to ParamValue.B(reading?.isLevel == true),
        CameraEventParam.ROLL_DEG to ParamValue.L(reading?.takeIf { it.isReliable }?.rollDegrees?.roundToLong() ?: 0L),
        CameraEventParam.SAVED_TO_LIBRARY to ParamValue.B(photo.savedToAlbum == true),
        CameraEventParam.ZOOM to ParamValue.D(round(zoomRatio * 10.0) / 10.0),
        CameraEventParam.FLASH_MODE to ParamValue.S(flash.raw),
    )
}
