// ☁️ 端末の傾きを重力のセンサーから読む（android-sky-camera 条件 5・6・12）
package com.yoshidometoru.soramoyou.feature.camera

import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import kotlinx.coroutines.flow.MutableStateFlow

/** 重力のセンサーが無い端末では、加速度のセンサーの値をならして使う（止まっていれば重力とほぼ同じ）。 */
internal class SensorTiltSource(private val sensors: SensorManager) : TiltSource, SensorEventListener {

    private val gravity: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)
    private val sensor: Sensor? = gravity ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    /** 1 回の値で動かす割合。重力のセンサーはならし済みなので、そのまま使う。 */
    private val weight = if (gravity != null) 1.0 else ACCELEROMETER_WEIGHT
    private var x = 0.0
    private var y = 0.0

    override val isAvailable: Boolean get() = sensor != null
    override val reading = MutableStateFlow<HorizonReading?>(null)

    override fun start() {
        reading.value = null
        sensor?.let { sensors.registerListener(this, it, UPDATE_MICROS) }
    }

    override fun stop() = sensors.unregisterListener(this)

    override fun onSensorChanged(event: SensorEvent) {
        val w = if (reading.value == null) 1.0 else weight
        x += (event.values[0] - x) * w
        y += (event.values[1] - y) * w
        reading.value = HorizonMath.reading(x, y)
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit

    private companion object {
        /** 1 秒に約 30 回（iOS と同じ）。 */
        const val UPDATE_MICROS = 33_000
        const val ACCELEROMETER_WEIGHT = 0.2
    }
}
