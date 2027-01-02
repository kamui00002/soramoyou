// ⭐️ 額縁の寸法の計算（気分フレーム）。Android の API に依存しない
package com.yoshidometoru.soramoyou.contract.mood

import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** 画素の四角。[right]・[bottom] は含まない。 */
data class PixelRect(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width: Int get() = right - left
    val height: Int get() = bottom - top
}

/**
 * ひとことを書く範囲。**元の写真の単位**（倍率を掛ける前）で持つ。帯の真ん中に置き、描くときに [MoodFrameLayout.scale] を掛ける。
 * こうすると、行の折り返しが倍率で変わらず、小さなプレビューと仕上がりが同じ並びになる。
 */
data class CaptionBox(val width: Double, val height: Double, val fontSize: Double)

/**
 * 額縁の付いた絵の寸法。焼き込みとプレビューの両方が使う（違うのは倍率 [scale] だけ）。
 *
 * 余白・帯・線・字の大きさの決め方は iOS の `ImageCompositor.layout`・`renderFrameLayer`・`drawCaption`（ImageCompositor.swift）と同じ。
 * ただし、帯と線の**位置**は写しではない：iOS の仕上がりでは上下の座標の取り違えで、帯が写真の裏に隠れ、線が下にずれる
 * （iOS のコードを Mac で動かして確かめた）。ここでは狙いの形、つまり写真のすぐ下に帯、写真のすぐ外に線を置く。
 *
 * 端の座標は、元の単位の位置に倍率を掛けて四捨五入する。幅を別々に丸めて足すと、長辺が上限を 1 超えうるため。
 * 端数が出るとき iOS の仕上がりは切り上げなので、同じ写真でも大きさが 1 画素違うことがある。
 * 帯と線は丸めた後の写真の端（[photo]）から置く。丸める前の位置で別に描くと、写真との間に 1 画素の隙間が空きうる。
 *
 * @property scale 元の写真の単位から画素への倍率（1 以下）
 * @property width 絵の幅（画素）
 * @property height 絵の高さ（画素）
 * @property photo 写真を描く所
 * @property plate 写真の下の帯。クラシックとマットは、ひとことが無ければ `null`。極端に細長い写真で 1 画素に満たないときも `null`
 * @property lineWidth 線の太さ（画素・小数）。クラシックとマットは写真のすぐ外を囲む線、バンドは帯の上辺の線
 * @property caption ひとことを書く範囲。ひとことか帯が無ければ `null`
 */
data class MoodFrameLayout(
    val scale: Double,
    val width: Int,
    val height: Int,
    val photo: PixelRect,
    val plate: PixelRect?,
    val lineWidth: Double,
    val caption: CaptionBox?,
) {
    companion object {
        /**
         * @param photoWidth 元の写真の幅（回転・切り抜きの後、縮める前の画素）。[photoHeight] も同じ。額縁の太さはこの幅で決まる
         * @param maxLongSide 額縁を含めた長辺の上限（画素）。小さい写真は拡大しない
         * @param maxScale 倍率の上限。読み込んだ絵が元より小さいとき（間引き）に、引き伸ばさないために使う
         */
        fun of(
            photoWidth: Int,
            photoHeight: Int,
            style: FrameStyle,
            hasCaption: Boolean,
            maxLongSide: Int,
            maxScale: Double = 1.0,
        ): MoodFrameLayout {
            require(photoWidth > 0 && photoHeight > 0) { "写真の寸法は 1 以上: $photoWidth×$photoHeight" }
            require(maxLongSide > 0) { "maxLongSide は 1 以上: $maxLongSide" }
            require(maxScale > 0) { "maxScale は正: $maxScale" }

            // 元の写真の単位での余白と帯（iOS の layout）
            val w = photoWidth.toDouble()
            val margin: Double // 左右と上下の余白
            val plateHeight: Double
            when (style) {
                FrameStyle.CLASSIC -> {
                    margin = max(20.0, w * 0.05)
                    plateHeight = if (hasCaption) max(64.0, w * 0.15) else 0.0
                }
                FrameStyle.MATTE -> {
                    margin = max(24.0, w * 0.06)
                    plateHeight = if (hasCaption) max(72.0, w * 0.17) else 0.0
                }
                FrameStyle.BOTTOM_BAND -> {
                    margin = 0.0
                    // 帯はこの形の個性なので、ひとことが無くても細く残す
                    plateHeight = if (hasCaption) max(80.0, w * 0.18) else w * 0.07
                }
            }
            val fullWidth = w + margin * 2
            val photoBottom = margin + photoHeight
            val fullHeight = photoBottom + plateHeight + margin
            val scale = minOf(1.0, maxScale, maxLongSide / max(fullWidth, fullHeight))

            // 極端に細長い写真でも、写真が 0 画素にならないようにする
            fun px(units: Double) = (units * scale).roundToInt()
            val left = px(margin)
            val photo = PixelRect(left, left, max(left + 1, px(margin + w)), max(left + 1, px(photoBottom)))
            // 無理に 1 画素にすると長辺が上限を超えうるので、1 画素に満たない帯は描かない
            val plate = PixelRect(photo.left, photo.bottom, photo.right, px(photoBottom + plateHeight)).takeIf { it.height > 0 }
            val lineUnits = when (style) {
                FrameStyle.CLASSIC -> max(3.0, fullWidth * 0.005)
                FrameStyle.MATTE -> max(3.0, fullWidth * 0.006)
                FrameStyle.BOTTOM_BAND -> max(4.0, fullWidth * 0.008)
            }
            return MoodFrameLayout(
                scale = scale,
                width = max(photo.right, px(fullWidth)),
                height = max(plate?.bottom ?: photo.bottom, px(fullHeight)),
                photo = photo,
                plate = plate,
                lineWidth = lineUnits * scale,
                // 帯の左右 6%・上下 16% を空ける（iOS の drawCaption）
                caption = if (hasCaption && plate != null) {
                    CaptionBox(
                        width = w * (1 - 0.06 * 2),
                        height = plateHeight * (1 - 0.16 * 2),
                        fontSize = max(16.0, min(plateHeight * 0.34, w * 0.05)),
                    )
                } else {
                    null
                },
            )
        }
    }
}
