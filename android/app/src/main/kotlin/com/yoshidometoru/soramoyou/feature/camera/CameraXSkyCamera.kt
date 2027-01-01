// ☁️ 端末の背面のカメラ（CameraX）。判断は持たず、開く・撮る・閉じるだけを行う（android-sky-camera）
package com.yoshidometoru.soramoyou.feature.camera

import android.content.Context
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import java.io.File
import kotlin.coroutines.cancellation.CancellationException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * カメラの動く長さは、画面の lifecycle でなく自前の [CameraLifecycle] で決める。画面の lifecycle につなぐと、
 * 撮っている間に画面が回転しただけでカメラが閉じ、その 1 枚を失う。
 */
internal class CameraXSkyCamera(private val context: Context) : SkyCameraDevice {

    override val surfaceRequest = MutableStateFlow<SurfaceRequest?>(null)
    override val status = MutableStateFlow(DeviceStatus.CLOSED)

    private class CameraLifecycle : LifecycleOwner {
        override val lifecycle = LifecycleRegistry(this)
    }

    private class Session(val owner: CameraLifecycle, val preview: Preview, val imageCapture: ImageCapture, val camera: Camera)

    private var session: Session? = null

    override val zoomRatio: Float get() = session?.camera?.cameraInfo?.zoomState?.value?.zoomRatio ?: 1f

    override suspend fun open(zoomRatio: Float): Boolean {
        close()
        status.value = DeviceStatus.OPENING
        try {
            val provider = ProcessCameraProvider.awaitInstance(context)
            val opened = bind(provider)
            session = opened
            if (zoomRatio != 1f) opened.camera.cameraControl.setZoomRatio(zoomRatio)
            return opened.camera.cameraInfo.hasFlashUnit()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            close()
            throw CameraException(CameraFailure.CONFIGURATION_FAILED, e)
        }
    }

    private fun bind(provider: ProcessCameraProvider): Session {
        // プレビューと写真を同じ 4:3 にして、画面のグリッドの枠と撮れる写真の枠をそろえる
        val sameShape = ResolutionSelector.Builder()
            .setAspectRatioStrategy(AspectRatioStrategy(AspectRatio.RATIO_4_3, AspectRatioStrategy.FALLBACK_RULE_AUTO))
            .build()
        val preview = Preview.Builder().setResolutionSelector(sameShape).build()
        preview.setSurfaceProvider { surfaceRequest.value = it }
        val imageCapture = ImageCapture.Builder()
            .setResolutionSelector(sameShape)
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY)
            .setJpegQuality(JPEG_QUALITY)
            .build()
        val owner = CameraLifecycle()
        val camera = provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, imageCapture)
        camera.cameraInfo.cameraState.observe(owner) { status.value = it.toStatus() }
        owner.lifecycle.currentState = Lifecycle.State.RESUMED
        return Session(owner, preview, imageCapture, camera)
    }

    override fun onDisplayRotation(rotation: Int) {
        session?.preview?.targetRotation = rotation
    }

    override suspend fun capture(file: File, rotation: Int, flash: FlashMode) {
        val imageCapture = session?.imageCapture ?: throw CameraException(CameraFailure.CAPTURE_FAILED)
        imageCapture.targetRotation = rotation
        imageCapture.flashMode = when (flash) {
            FlashMode.OFF -> ImageCapture.FLASH_MODE_OFF
            FlashMode.AUTO -> ImageCapture.FLASH_MODE_AUTO
            FlashMode.ON -> ImageCapture.FLASH_MODE_ON
        }
        suspendCancellableCoroutine { continuation ->
            val onSaved = object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(output: ImageCapture.OutputFileResults) {
                    // 待つ側がもういなければ（画面ごと閉じた）、書き終えた写真を残さない
                    if (continuation.isActive) continuation.resume(Unit) else file.delete()
                }

                override fun onError(exception: ImageCaptureException) {
                    if (continuation.isActive) continuation.resumeWithException(CameraException(CameraFailure.CAPTURE_FAILED, exception))
                }
            }
            imageCapture.takePicture(
                ImageCapture.OutputFileOptions.Builder(file).build(),
                ContextCompat.getMainExecutor(context),
                onSaved,
            )
        }
    }

    override fun close() {
        // DESTROYED にすると、CameraX が自分で外してカメラを閉じる
        session?.owner?.lifecycle?.currentState = Lifecycle.State.DESTROYED
        session = null
        surfaceRequest.value = null
        status.value = DeviceStatus.CLOSED
    }

    private companion object {
        /** 編集と投稿でもう一度圧縮するので、ここでは画質を落としすぎない。 */
        const val JPEG_QUALITY = 95
    }
}

/** PENDING_OPEN は、カメラが空くのを待っている状態（エラーが付かないこともある）。 */
internal fun CameraState.toStatus(): DeviceStatus = when {
    error?.type == CameraState.ErrorType.CRITICAL -> DeviceStatus.BROKEN
    error != null || type == CameraState.Type.PENDING_OPEN -> DeviceStatus.WAITING
    type == CameraState.Type.OPEN -> DeviceStatus.OPEN
    else -> DeviceStatus.OPENING
}
