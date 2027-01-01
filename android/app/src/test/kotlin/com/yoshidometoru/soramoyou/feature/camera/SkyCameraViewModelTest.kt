// ⭐️ 空カメラの状態の試験：開く・撮る・残す・渡す・失敗・裏に回る（android-sky-camera 条件 3・5・8・11〜13）
package com.yoshidometoru.soramoyou.feature.camera

import androidx.camera.core.SurfaceRequest
import com.yoshidometoru.soramoyou.data.camera.CapturedPhoto
import com.yoshidometoru.soramoyou.data.camera.CapturedPhotoFolder
import com.yoshidometoru.soramoyou.data.photoexport.PendingPhoto
import com.yoshidometoru.soramoyou.data.photoexport.PhotoAlbum
import com.yoshidometoru.soramoyou.feature.RecordingFeatureAnalytics
import com.yoshidometoru.soramoyou.feature.immediateScope
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.ParamValue
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.time.Instant
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow

class SkyCameraViewModelTest {

    private val root: File = Files.createTempDirectory("camera").toFile()
    private val directory = File(root, "captured_photos")
    private val device = FakeDevice()
    private val tilt = FakeTilt()
    private val settings = FakeSettings()
    private val album = FakeAlbum()
    private val analytics = RecordingFeatureAnalytics()
    private val shutterAt = Instant.parse("2027-01-01T08:15:30Z")

    private fun newViewModel(album: PhotoAlbum? = this.album, scope: CoroutineScope = immediateScope(), waitMillis: Long = Long.MAX_VALUE) =
        SkyCameraViewModel(
            device, tilt, settings, CapturedPhotoFolder(directory), album, analytics, scope, Dispatchers.Unconfined, { shutterAt }, waitMillis,
        )

    /** 開いて、撮れるところまで進める。 */
    private fun ready(viewModel: SkyCameraViewModel = newViewModel()): SkyCameraViewModel = viewModel.apply {
        show()
        onStart(displayRotation = 0)
    }

    private val SkyCameraViewModel.now get() = state.value
    private fun events(name: EventName) = analytics.events.filter { it.first == name }.map { it.second }
    private fun files() = directory.listFiles().orEmpty().toList()

    @AfterTest
    fun cleanUp() {
        root.deleteRecursively()
    }

    // ── 開く・閉じる ──

    @Test
    fun `許可があれば開いて1回だけ計測し、許可が無ければ開かずに計測する`() {
        val viewModel = newViewModel()
        viewModel.onPermissionDenied()
        assertFalse(viewModel.now.isShown)

        viewModel.show()
        viewModel.show()

        assertTrue(viewModel.now.isShown)
        assertEquals(
            listOf("denied", "authorized").map { mapOf("authorization" to ParamValue.S(it)) },
            events(EventName.CAMERA_OPENED),
        )
    }

    @Test
    fun `カメラが開き終わるまではシャッターを押せない`() {
        device.statusOnOpen = DeviceStatus.OPENING
        val viewModel = ready()
        viewModel.shoot()
        assertFalse(viewModel.now.canShoot)
        assertEquals(0, device.shots.size)

        device.status.value = DeviceStatus.OPEN
        assertTrue(viewModel.now.canShoot)
    }

    @Test
    fun `裏に回るとカメラと傾きが止まり、戻ると同じ拡大率で再開する`() {
        val viewModel = ready()
        assertTrue(tilt.isRunning)
        device.zoomRatio = 2.5f

        viewModel.onStop()
        assertFalse(device.isOpen)
        assertFalse(tilt.isRunning)
        assertFalse(viewModel.now.canShoot)
        assertTrue(viewModel.now.isShown)

        viewModel.onStart(displayRotation = 1)
        assertTrue(device.isOpen)
        assertTrue(tilt.isRunning)
        assertEquals(listOf(1f, 2.5f), device.openedZooms)
    }

    @Test
    fun `閉じるとカメラと傾きが止まり、開き直すと拡大率は戻る`() {
        val viewModel = ready()
        device.zoomRatio = 2.5f
        viewModel.close()
        assertFalse(viewModel.now.isShown)
        assertFalse(device.isOpen)
        assertFalse(tilt.isRunning)

        ready(viewModel)
        assertEquals(listOf(1f, 1f), device.openedZooms)
    }

    // ── 撮る ──

    @Test
    fun `2回押しても1枚だけ撮り、撮っている間は閉じられない`() {
        device.hold = CompletableDeferred()
        val viewModel = ready()
        viewModel.shoot()
        viewModel.shoot()
        viewModel.close()
        assertEquals(1, device.shots.size)
        assertTrue(viewModel.now.isShown)
        assertTrue(device.isOpen)

        device.hold?.complete(Unit)
        // 投稿の画面へ渡し終えるまでは、まだ撮っている扱い
        viewModel.close()
        assertTrue(viewModel.now.isCapturing)
        val photo = assertNotNull(viewModel.now.captured)
        assertContentEquals(JPEG, photo.file.readBytes())

        viewModel.onHandedOver()
        assertEquals(SkyCameraUiState(), viewModel.now)
        assertFalse(device.isOpen)
        // 渡した写真を消すのは、受け取った側
        assertEquals(listOf(photo.file), files())
    }

    @Test
    fun `撮っている間に裏に回ったら、撮り終えてからカメラを閉じ、写真は残る`() {
        device.hold = CompletableDeferred()
        val viewModel = ready()
        viewModel.shoot()
        viewModel.onStop()
        assertTrue(device.isOpen)

        device.hold?.complete(Unit)
        assertFalse(device.isOpen)
        assertNotNull(viewModel.now.captured)
    }

    @Test
    fun `撮っている間に画面が回っても、カメラを開き直さずに撮り終える`() {
        device.hold = CompletableDeferred()
        val viewModel = ready()
        viewModel.shoot()
        viewModel.onStop()
        viewModel.onStart(displayRotation = 1)
        assertEquals(1, device.openedZooms.size)

        device.hold?.complete(Unit)
        assertNotNull(viewModel.now.captured)
    }

    @Test
    fun `写真の向きは端末の構えに合わせ、真上を向けたら画面の向きにする`() {
        tilt.reading.value = HorizonMath.reading(9.80665, 0.0)
        val viewModel = ready()
        viewModel.shoot()
        assertEquals(1, device.shots.single().rotation)
        viewModel.onHandedOver()

        tilt.reading.value = HorizonMath.reading(0.0, 0.0)
        viewModel.show()
        viewModel.onStart(displayRotation = 3)
        viewModel.shoot()
        assertEquals(3, device.shots.last().rotation)
    }

    @Test
    fun `横に構えてから真上を向けて撮ったら、横の構えのまま撮る`() {
        val viewModel = ready()
        tilt.reading.value = HorizonMath.reading(9.80665, 0.0)
        tilt.reading.value = HorizonMath.reading(0.0, 0.0)
        viewModel.shoot()
        assertEquals(1, device.shots.single().rotation)
    }

    @Test
    fun `傾きを測れない端末では、開いた後に回した画面の向きで撮る`() {
        tilt.isAvailable = false
        val viewModel = ready()
        viewModel.onDisplayRotation(3)
        viewModel.shoot()
        assertEquals(3, device.shots.single().rotation)
    }

    @Test
    fun `傾きが求まらないときは、ずれを0で計測する`() {
        tilt.reading.value = HorizonReading(rollDegrees = 30.0, isLevel = false, isReliable = false, deviceDegrees = 0)
        ready().shoot()
        assertEquals(ParamValue.L(0), events(EventName.CAMERA_CAPTURE).single()["roll_deg"])
    }

    @Test
    fun `シャッターを押した時刻と、写真アプリに残せたかを渡す`() {
        val viewModel = ready()
        viewModel.shoot()
        val photo = assertNotNull(viewModel.now.captured)
        assertEquals(CapturedPhoto(photo.file, shutterAt, savedToAlbum = true), photo)
        assertContentEquals(JPEG, album.published.single())
    }

    @Test
    fun `写真アプリに残せなくても撮影は成功し、書きかけは消す`() {
        album.failsToWrite = true
        val viewModel = ready()
        viewModel.shoot()
        assertEquals(false, viewModel.now.captured?.savedToAlbum)
        assertNull(viewModel.now.failure)
        assertEquals(1, album.discarded)
        assertEquals(ParamValue.B(false), events(EventName.CAMERA_CAPTURE).single()["saved_to_library"])
    }

    @Test
    fun `写真アプリに残さない端末では、残せなかったとは言わない`() {
        val viewModel = ready(newViewModel(album = null))
        viewModel.shoot()
        assertNull(assertNotNull(viewModel.now.captured).savedToAlbum)
    }

    @Test
    fun `撮った時の様子を計測する`() {
        device.zoomRatio = 1.26f
        device.hasFlash = true
        tilt.reading.value = HorizonReading(rollDegrees = -2.6, isLevel = false, isReliable = true, deviceDegrees = 0)
        val viewModel = ready()
        viewModel.toggleGrid()
        viewModel.nextFlash()
        viewModel.shoot()
        assertEquals(
            mapOf(
                "grid_enabled" to ParamValue.B(false),
                "horizon_enabled" to ParamValue.B(true),
                "is_level" to ParamValue.B(false),
                "roll_deg" to ParamValue.L(-3),
                "saved_to_library" to ParamValue.B(true),
                "zoom" to ParamValue.D(1.3),
                "flash_mode" to ParamValue.S("auto"),
            ),
            events(EventName.CAMERA_CAPTURE).single(),
        )
        assertEquals(FlashMode.AUTO, device.shots.single().flash)
    }

    @Test
    fun `フラッシュも傾きも無い端末では、使っていない値にする`() {
        settings.saved = CameraSettings(flash = FlashMode.ON)
        tilt.isAvailable = false
        ready().shoot()
        assertEquals(FlashMode.OFF, device.shots.single().flash)
        val params = events(EventName.CAMERA_CAPTURE).single()
        assertEquals(ParamValue.S("off"), params["flash_mode"])
        assertEquals(ParamValue.B(false), params["horizon_enabled"])
        assertEquals(ParamValue.L(0), params["roll_deg"])
    }

    // ── 失敗 ──

    @Test
    fun `撮影に失敗したら理由を1回だけ記録し、一時ファイルを残さず、閉じられる`() {
        device.failure = CameraFailure.CAPTURE_FAILED
        val viewModel = ready()
        viewModel.shoot()
        assertEquals(CameraFailure.CAPTURE_FAILED, viewModel.now.failure)
        assertNull(viewModel.now.captured)
        assertEquals(emptyList(), files())
        assertEquals(listOf(mapOf("reason" to ParamValue.S("capture_failed"))), events(EventName.CAMERA_ERROR))
        assertEquals(0, events(EventName.CAMERA_CAPTURE).size)
        assertEquals(0, album.published.size)

        viewModel.close()
        assertFalse(viewModel.now.isShown)
        // 開き直せば、また撮れる
        device.failure = null
        ready(viewModel).shoot()
        assertNotNull(viewModel.now.captured)
    }

    @Test
    fun `思わぬ例外でも落ちずに、撮影の失敗として知らせる`() {
        device.crash = IllegalStateException()
        val viewModel = ready()
        viewModel.shoot()
        assertEquals(CameraFailure.CAPTURE_FAILED, viewModel.now.failure)
        assertEquals(emptyList(), files())
    }

    @Test
    fun `準備に失敗したら理由を出す`() {
        device.openFailure = CameraFailure.CONFIGURATION_FAILED
        assertEquals(CameraFailure.CONFIGURATION_FAILED, ready().now.failure)
    }

    @Test
    fun `ほかのアプリが使っているときは少し待ち、それでも空かなければ理由を出す`() {
        val patient = ready()
        device.status.value = DeviceStatus.WAITING
        assertNull(patient.now.failure)
        assertFalse(patient.now.canShoot)
        device.status.value = DeviceStatus.OPEN
        assertTrue(patient.now.canShoot)
        patient.close()

        val impatient = ready(newViewModel(waitMillis = 0))
        device.status.value = DeviceStatus.WAITING
        assertEquals(CameraFailure.DEVICE_UNAVAILABLE, impatient.now.failure)
    }

    @Test
    fun `待っても直らない失敗は、すぐ理由を出す`() {
        val viewModel = ready()
        device.status.value = DeviceStatus.BROKEN
        assertEquals(CameraFailure.DEVICE_UNAVAILABLE, viewModel.now.failure)
    }

    @Test
    fun `画面ごと消えたら、撮りかけの一時ファイルを残さない`() {
        device.hold = CompletableDeferred()
        device.writesBeforeHold = true
        val scope = immediateScope()
        val viewModel = ready(newViewModel(scope = scope))
        viewModel.shoot()
        assertEquals(1, files().size)
        scope.cancel()
        assertEquals(emptyList(), files())
    }

    // ── 設定 ──

    @Test
    fun `グリッドと水平線は最初は入、フラッシュは切で、変えた値を覚える`() {
        val viewModel = ready()
        assertEquals(CameraSettings(grid = true, horizon = true, flash = FlashMode.OFF), viewModel.now.settings)
        viewModel.toggleGrid()
        viewModel.toggleHorizon()
        viewModel.nextFlash()
        viewModel.nextFlash()
        val changed = CameraSettings(grid = false, horizon = false, flash = FlashMode.ON)
        assertEquals(changed, settings.saved)
        assertEquals(changed, newViewModel().apply { show() }.now.settings)
        assertEquals(FlashMode.OFF, FlashMode.ON.next)
    }

    private companion object {
        val JPEG = byteArrayOf(1, 2, 3)
    }

    private class Shot(val rotation: Int, val flash: FlashMode)

    private class FakeDevice : SkyCameraDevice {
        override val surfaceRequest = MutableStateFlow<SurfaceRequest?>(null)
        override val status = MutableStateFlow(DeviceStatus.CLOSED)
        override var zoomRatio = 1f
        var hasFlash = false
        var statusOnOpen = DeviceStatus.OPEN
        var openFailure: CameraFailure? = null
        var failure: CameraFailure? = null
        var crash: Exception? = null
        var hold: CompletableDeferred<Unit>? = null
        var writesBeforeHold = false
        val openedZooms = mutableListOf<Float>()
        val shots = mutableListOf<Shot>()
        val isOpen get() = status.value != DeviceStatus.CLOSED

        override suspend fun open(zoomRatio: Float): Boolean {
            openedZooms += zoomRatio
            openFailure?.let { throw CameraException(it) }
            status.value = statusOnOpen
            return hasFlash
        }

        override fun onDisplayRotation(rotation: Int) = Unit

        override suspend fun capture(file: File, rotation: Int, flash: FlashMode) {
            shots += Shot(rotation, flash)
            if (writesBeforeHold) file.writeBytes(JPEG)
            hold?.await()
            file.writeBytes(JPEG)
            crash?.let { throw it }
            failure?.let { throw CameraException(it) }
        }

        override fun close() {
            status.value = DeviceStatus.CLOSED
        }
    }

    private class FakeTilt : TiltSource {
        override var isAvailable = true
        override val reading = MutableStateFlow<HorizonReading?>(null)
        var isRunning = false
        override fun start() {
            isRunning = true
        }

        override fun stop() {
            isRunning = false
        }
    }

    private class FakeSettings : CameraSettingsStore {
        var saved = CameraSettings()
        override fun load() = saved
        override fun save(settings: CameraSettings) {
            saved = settings
        }
    }

    private class FakeAlbum : PhotoAlbum {
        var failsToWrite = false
        var discarded = 0
        val published = mutableListOf<ByteArray>()
        override fun create() = object : PendingPhoto {
            private var bytes = ByteArray(0)
            override fun write(jpeg: ByteArray) {
                if (failsToWrite) throw IOException()
                bytes = jpeg
            }

            override fun publish() {
                published += bytes
            }

            override fun discard() {
                discarded++
            }
        }
    }
}
