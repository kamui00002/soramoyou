// ⭐️ 水平線ガイドと撮る向きの計算（android-sky-camera 条件 5・6。iOS の HorizonMath.swift と同じ結果になる）
package com.yoshidometoru.soramoyou.feature.camera

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.round

/**
 * 端末の傾きの読み取り 1 回分。
 *
 * @property rollDegrees いちばん近い基準の角（0・90・180・270 度）からのずれ（-45〜45）。画面の上で時計回りが正。
 * @property isLevel 水平とみなせるか。[isReliable] でなければ必ず false。
 * @property isReliable 傾きが求まるか。真上（空）や真下を向けると求まらない。
 * @property deviceDegrees 端末を、ふつうの持ち方から反時計回りに何度回して構えているか（0・90・180・270）。
 */
data class HorizonReading(val rollDegrees: Double, val isLevel: Boolean, val isReliable: Boolean, val deviceDegrees: Int)

/** 水平線ガイドの 2 本の線の角度（画面の上で時計回りが正）。[reference] は水平になる向き、[moving] は今の傾き。 */
data class GuideAngles(val reference: Double, val moving: Double)

object HorizonMath {

    /** 水平とみなすずれ（度）。 */
    const val LEVEL_TOLERANCE_DEGREES = 1.0

    /** 画面の面に沿った重力の割合がこれより小さければ、傾きは求まらないとみなす。 */
    const val RELIABILITY_THRESHOLD = 0.25

    /** 重力の大きさ（m/s²。`SensorManager.STANDARD_GRAVITY` と同じ）。 */
    private const val STANDARD_GRAVITY = 9.80665

    /**
     * 重力センサーの値（m/s²）から傾きを求める。
     * Android の値は、立てて持つと y が +9.8 になる（iOS の重力とは符号が逆）ので、角度の式の符号も iOS と逆にしてある。
     */
    fun reading(x: Double, y: Double): HorizonReading {
        val isReliable = hypot(x, y) / STANDARD_GRAVITY >= RELIABILITY_THRESHOLD
        val degrees = Math.toDegrees(atan2(x, y))
        val quarter = round(degrees / 90.0)
        val roll = degrees - quarter * 90.0
        return HorizonReading(
            rollDegrees = roll,
            isLevel = isReliable && abs(roll) <= LEVEL_TOLERANCE_DEGREES,
            isReliable = isReliable,
            deviceDegrees = quarter.toInt().mod(4) * 90,
        )
    }

    /**
     * ガイドの線の角度。画面の回転を止めて横に構えると、画面は縦のままで端末だけが回るので、その差の分だけ線を回す。
     *
     * @param displayRotation 画面の回転（`Display.getRotation()`。1 は、端末を反時計回りに 90 度回したときの値）。
     */
    fun guideAngles(reading: HorizonReading, displayRotation: Int): GuideAngles {
        val reference = normalized(reading.deviceDegrees - displayRotation * 90.0)
        return GuideAngles(reference, normalized(reference + reading.rollDegrees))
    }

    /**
     * 撮る写真の向き（`Surface.ROTATION_*` と同じ 0〜3）。傾きが求まらない間（空の真上を撮るときなど）は [previous] のまま。
     */
    fun captureRotation(previous: Int, reading: HorizonReading?): Int =
        if (reading?.isReliable == true) reading.deviceDegrees / 90 else previous

    /** 角度を -180 より大きく 180 以下にそろえる。 */
    fun normalized(degrees: Double): Double {
        val value = degrees % 360.0
        return when {
            value > 180.0 -> value - 360.0
            value <= -180.0 -> value + 360.0
            else -> value
        }
    }
}
