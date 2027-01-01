// ⭐️ CameraX の状態を、空カメラの状態に直す所の試験（android-sky-camera 条件 8・11）
package com.yoshidometoru.soramoyou.feature.camera

import androidx.camera.core.CameraState
import kotlin.test.Test
import kotlin.test.assertEquals

class CameraStatusTest {

    private fun status(type: CameraState.Type, error: Int? = null) =
        CameraState.create(type, error?.let { CameraState.StateError.create(it) }).toStatus()

    @Test
    fun `撮れるのは開き終わってからで、空き待ちはエラーが無くても待ちにする`() {
        assertEquals(DeviceStatus.OPENING, status(CameraState.Type.OPENING))
        assertEquals(DeviceStatus.OPEN, status(CameraState.Type.OPEN))
        assertEquals(DeviceStatus.WAITING, status(CameraState.Type.PENDING_OPEN))
    }

    @Test
    fun `空けば直るエラーは待ち、直らないエラーは使えないとする`() {
        assertEquals(DeviceStatus.WAITING, status(CameraState.Type.PENDING_OPEN, CameraState.ERROR_CAMERA_IN_USE))
        assertEquals(DeviceStatus.WAITING, status(CameraState.Type.OPENING, CameraState.ERROR_OTHER_RECOVERABLE_ERROR))
        assertEquals(DeviceStatus.BROKEN, status(CameraState.Type.CLOSED, CameraState.ERROR_CAMERA_DISABLED))
    }
}
