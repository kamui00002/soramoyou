// ⭐️ 空カメラの絵
package com.yoshidometoru.soramoyou.feature.camera

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/** 3×3 のます目。Material Icons の GridOn と同じ形。 */
internal val GridIcon: ImageVector = pathIcon(
    "CameraGrid",
    "M20,2L4,2c-1.1,0 -2,0.9 -2,2v16c0,1.1 0.9,2 2,2h16c1.1,0 2,-0.9 2,-2L22,4c0,-1.1 -0.9,-2 -2,-2zM8,20L4,20v-4h4v4zM8,14L4,14v-4h4v4z" +
        "M8,8L4,8L4,4h4v4zM14,20h-4v-4h4v4zM14,14h-4v-4h4v4zM14,8h-4L10,4h4v4zM20,20h-4v-4h4v4zM20,14h-4v-4h4v4zM20,8h-4L16,4h4v4z",
)

/** 水平の線と、まん中の輪（水準器）。 */
internal val HorizonIcon: ImageVector = pathIcon(
    "CameraHorizon",
    "M1,11h5v2H1zM18,11h5v2h-5zM12,7c-2.76,0 -5,2.24 -5,5s2.24,5 5,5 5,-2.24 5,-5 -2.24,-5 -5,-5z" +
        "M12,9c1.66,0 3,1.34 3,3s-1.34,3 -3,3 -3,-1.34 -3,-3 1.34,-3 3,-3z",
)

/** 稲妻。Material Icons の FlashOn・FlashOff・FlashAuto と同じ形。 */
internal val FlashMode.icon: ImageVector
    get() = when (this) {
        FlashMode.ON -> FlashOnIcon
        FlashMode.OFF -> FlashOffIcon
        FlashMode.AUTO -> FlashAutoIcon
    }

private val FlashOnIcon = pathIcon("CameraFlashOn", "M7,2v11h3v9l7,-12h-4l4,-8z")
private val FlashOffIcon = pathIcon(
    "CameraFlashOff",
    "M3.27,3L2,4.27l5,5V13h3v9l3.58,-6.14L17.73,20 19,18.73 3.27,3zM17,10h-4l4,-8H7v2.18l8.46,8.46L17,10z",
)
private val FlashAutoIcon = pathIcon(
    "CameraFlashAuto",
    "M3,2v12h3v9l7,-12H9l4,-9H3zM19,2h-2l-3.2,9h1.9l0.7,-2h3.2l0.7,2h1.9L19,2zM16.85,7.65L18,4l1.15,3.65h-2.3z",
)
