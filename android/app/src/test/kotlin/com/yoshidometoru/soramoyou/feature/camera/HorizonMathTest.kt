// ⭐️ 水平線ガイドと撮る向きの計算の試験。期待する値は iOS の SkyCameraHorizonMathTests.swift と同じ
package com.yoshidometoru.soramoyou.feature.camera

import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class HorizonMathTest {

    /** iOS の試験の重力の値（単位は G・立てて持つと y が -1）を、Android のセンサーの値（m/s²・符号が逆）にして渡す。 */
    private fun ios(gravityX: Double, gravityY: Double) = HorizonMath.reading(-gravityX * 9.80665, -gravityY * 9.80665)

    /** 端末を反時計回りに [degrees] 度回したときの読み取り。 */
    private fun turned(degrees: Double): HorizonReading {
        val radians = Math.toRadians(degrees)
        return ios(-sin(radians), -cos(radians))
    }

    @Test
    fun `立てて持つと水平`() {
        // センサーの値をそのまま書く：Android は立てて持つと y が +9.8
        val reading = HorizonMath.reading(0.0, 9.80665)
        assertEquals(0.0, reading.rollDegrees, 0.001)
        assertTrue(reading.isLevel)
        assertTrue(reading.isReliable)
        assertEquals(0, reading.deviceDegrees)
    }

    @Test
    fun `時計回りに5度傾けると、ずれは負の5度で水平ではない`() {
        val reading = turned(-5.0)
        assertEquals(-5.0, reading.rollDegrees, 0.01)
        assertFalse(reading.isLevel)
        assertTrue(reading.isReliable)
        assertEquals(0, reading.deviceDegrees)
    }

    @Test
    fun `反時計回りに5度傾けると、ずれは正の5度`() {
        val reading = turned(5.0)
        assertEquals(5.0, reading.rollDegrees, 0.01)
        assertEquals(0, reading.deviceDegrees)
    }

    @Test
    fun `許す幅は1度まで`() {
        assertTrue(turned(0.5).isLevel)
        assertTrue(turned(-0.99).isLevel)
        assertFalse(turned(1.01).isLevel)
    }

    @Test
    fun `横と上下逆でも、その構えの水平を示す`() {
        assertEquals(HorizonReading(0.0, isLevel = true, isReliable = true, deviceDegrees = 90), ios(-1.0, 0.0))
        assertEquals(270, ios(1.0, 0.0).deviceDegrees)
        assertTrue(ios(1.0, 0.0).isLevel)
        assertEquals(180, ios(0.0, 1.0).deviceDegrees)
        assertTrue(ios(0.0, 1.0).isLevel)
    }

    @Test
    fun `空の真上を向けると、傾きは求まらず、水平とも言わない`() {
        val reading = ios(0.0, -0.1)
        assertFalse(reading.isReliable)
        assertFalse(reading.isLevel)
        // 境の値ちょうどは求まる側
        assertTrue(ios(0.0, -HorizonMath.RELIABILITY_THRESHOLD).isReliable)
    }

    @Test
    fun `画面も一緒に回っていれば、基準の線は画面の水平のまま`() {
        val angles = HorizonMath.guideAngles(turned(95.0), displayRotation = 1)
        assertEquals(0.0, angles.reference, 0.01)
        assertEquals(5.0, angles.moving, 0.01)
    }

    @Test
    fun `画面の回転を止めて横に構えると、端末の回転の分だけ線を回す`() {
        val left = HorizonMath.guideAngles(turned(95.0), displayRotation = 0)
        assertEquals(90.0, left.reference, 0.01)
        assertEquals(95.0, left.moving, 0.01)
        assertEquals(-90.0, HorizonMath.guideAngles(turned(270.0), displayRotation = 0).reference, 0.01)
    }

    @Test
    fun `角度は負の180度より大きく180度以下にそろえる`() {
        assertEquals(-90.0, HorizonMath.normalized(270.0), 0.001)
        assertEquals(180.0, HorizonMath.normalized(180.0), 0.001)
        assertEquals(180.0, HorizonMath.normalized(-180.0), 0.001)
        assertEquals(90.0, HorizonMath.normalized(-270.0), 0.001)
    }

    @Test
    fun `撮る向きは端末の構えに合わせ、真上を向けている間は前の向きのまま`() {
        // android.view.Surface の定数：ROTATION_90 は、端末を反時計回りに 90 度回したとき
        assertEquals(1, HorizonMath.captureRotation(previous = 0, turned(90.0)))
        assertEquals(3, HorizonMath.captureRotation(previous = 0, turned(-90.0)))
        assertEquals(0, HorizonMath.captureRotation(previous = 1, turned(0.0)))
        assertEquals(1, HorizonMath.captureRotation(previous = 1, ios(0.0, -0.1)))
        assertEquals(1, HorizonMath.captureRotation(previous = 1, null))
    }
}
