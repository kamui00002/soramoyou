// ⭐️ 空カメラの画面の色。黒い地に映像が載る画面なので、端末の明暗の設定によらず同じ色を使う
package com.yoshidometoru.soramoyou.ui.theme

import androidx.compose.ui.graphics.Color

object CameraColors {
    /** グリッドと、水平になる向きの線。 */
    val guide = Color.White.copy(alpha = 0.35f)

    /** 今の傾きの線。水平になったら [level] に変わる。 */
    val horizon = Color.White.copy(alpha = 0.9f)
    val level = Color.Green

    /** 線の下に敷く影。 */
    val lineShadow = Color.Black.copy(alpha = 0.25f)

    /** 映像の上のボタンの地。 */
    val buttonScrim = Color.Black.copy(alpha = 0.35f)

    /** 入になっているボタンの絵と、ピントの枠。 */
    val active = Color.Yellow
}
