// ⭐️ 空カメラの状態と、端末のカメラ・設定の口（android-sky-camera）
package com.yoshidometoru.soramoyou.feature.camera

import android.content.SharedPreferences
import androidx.annotation.StringRes
import androidx.camera.core.SurfaceRequest
import androidx.core.content.edit
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.camera.CapturedPhoto
import java.io.File
import kotlinx.coroutines.flow.StateFlow

/** フラッシュ。[raw] は計測の `flash_mode` の値（iOS の SkyCameraFlashMode と同じ）で、端末にもこの値で覚える。 */
enum class FlashMode(val raw: String, @param:StringRes val label: Int) {
    OFF("off", R.string.camera_flash_off),
    AUTO("auto", R.string.camera_flash_auto),
    ON("on", R.string.camera_flash_on),
    ;

    /** ボタンを押したときの次の値。 */
    val next: FlashMode get() = entries[(ordinal + 1) % entries.size]
}

/** カメラを使えない・撮れない理由。[reason] は計測の `camera_error` の値（iOS の SkyCameraError と同じ）。 */
enum class CameraFailure(val reason: String, @param:StringRes val message: Int) {
    DEVICE_UNAVAILABLE("device_unavailable", R.string.camera_error_unavailable),
    CONFIGURATION_FAILED("configuration_failed", R.string.camera_error_preparation),
    CAPTURE_FAILED("capture_failed", R.string.camera_error_capture),
}

class CameraException(val failure: CameraFailure, cause: Throwable? = null) : Exception(failure.reason, cause)

/** 端末のカメラの様子。 */
enum class DeviceStatus {
    CLOSED,
    OPENING,
    OPEN,

    /** 今は使えないが、空けば自分でつながる（ほかのアプリが使っているなど）。 */
    WAITING,

    /** 待っても直らない。 */
    BROKEN,
}

/** 端末の背面のカメラ。全部メインスレッドから呼ぶ。 */
interface SkyCameraDevice {
    /** プレビューを描く場所の求め。開いていなければ null。 */
    val surfaceRequest: StateFlow<SurfaceRequest?>

    val status: StateFlow<DeviceStatus>

    /** 今の拡大率。開いていなければ 1。 */
    val zoomRatio: Float

    /** 開いて、フラッシュがあるかを返す。開けなければ [CameraException]。 */
    suspend fun open(zoomRatio: Float): Boolean

    /** 画面の回転（`Display.getRotation()`）が変わった。 */
    fun onDisplayRotation(rotation: Int)

    /** 1 枚撮って [file] に書く。[rotation] は撮る向き（`Surface.ROTATION_*`）。撮れなければ [CameraException]。 */
    suspend fun capture(file: File, rotation: Int, flash: FlashMode)

    fun close()
}

/** 端末の傾き。 */
interface TiltSource {
    /** 傾きを測れる端末か。 */
    val isAvailable: Boolean

    /** 今の傾き。まだ測れていなければ null。 */
    val reading: StateFlow<HorizonReading?>

    fun start()
    fun stop()
}

/** 端末が覚える設定。 */
data class CameraSettings(val grid: Boolean = true, val horizon: Boolean = true, val flash: FlashMode = FlashMode.OFF)

interface CameraSettingsStore {
    fun load(): CameraSettings
    fun save(settings: CameraSettings)
}

class PreferencesCameraSettingsStore(private val preferences: SharedPreferences) : CameraSettingsStore {
    override fun load(): CameraSettings {
        val default = CameraSettings()
        return CameraSettings(
            grid = preferences.getBoolean(KEY_GRID, default.grid),
            horizon = preferences.getBoolean(KEY_HORIZON, default.horizon),
            flash = preferences.getString(KEY_FLASH, null).let { raw -> FlashMode.entries.find { it.raw == raw } } ?: default.flash,
        )
    }

    override fun save(settings: CameraSettings) = preferences.edit {
        putBoolean(KEY_GRID, settings.grid)
        putBoolean(KEY_HORIZON, settings.horizon)
        putString(KEY_FLASH, settings.flash.raw)
    }

    private companion object {
        const val KEY_GRID = "grid"
        const val KEY_HORIZON = "horizon"
        const val KEY_FLASH = "flash"
    }
}

/**
 * 空カメラの画面の状態。
 *
 * @property isShown カメラの画面を出している。
 * @property isReady シャッターを押せる準備ができている。
 * @property isCapturing 撮り始めてから、写真を投稿の画面へ渡し終えるまで。この間は閉じられない。
 * @property captured 撮れて、投稿の画面へ渡すのを待っている写真。
 * @property failure 使えない・撮れない理由。出したら、閉じるしかない。
 */
data class SkyCameraUiState(
    val isShown: Boolean = false,
    val isReady: Boolean = false,
    val isCapturing: Boolean = false,
    val hasFlash: Boolean = false,
    val settings: CameraSettings = CameraSettings(),
    val captured: CapturedPhoto? = null,
    val failure: CameraFailure? = null,
) {
    val canShoot: Boolean get() = isShown && isReady && !isCapturing && failure == null
}
