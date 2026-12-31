// ⭐️ 投稿詳細の写真の「横にめくる並び」と「全画面ビューア」の計算（Compose から切り離した純粋な関数。JVM の単体テストで固定する）
package com.yoshidometoru.soramoyou.feature.detail

import kotlin.math.max
import kotlin.math.min

/**
 * 写真の大きさ（幅・高さ。単位は呼び出し側で決める。ビューアでは px）。
 * Compose の `Size` を使わないのは、この計算を Compose から切り離し、JVM の単体テストだけで確かめるため。
 */
internal data class ViewerSize(val width: Float, val height: Float)

/** ずらしの量（右・下が正）。[ViewerSize] と同じ理由で Compose の `Offset` を使わない。 */
internal data class ViewerOffset(val x: Float, val y: Float) {
    companion object {
        val Zero = ViewerOffset(0f, 0f)
    }
}

/**
 * 全画面のビューアと、詳細の写真の並びの計算（iOS の `PostPhotoViewerMath`（PostPhotoViewer.swift）と、
 * HomeView.swift の `carouselAspectRatio` の式と値をそのまま写す）。
 *
 * iOS の「pt」は Android の「dp」に読み替える。そのため、距離の定数・引数は dp のつもりで持ち、
 * 呼び出し側が px を密度で割って渡す（ここは密度を知らない）。
 *
 * どの関数も、入力だけで答えが決まる（状態を持たない）。
 */
internal object PostPhotoViewerMath {

    // MARK: - 定数

    /** 拡大率の下限（等倍より小さくしない）。 */
    const val MIN_SCALE: Float = 1f

    /** 拡大率の上限（iOS と同じ 4 倍）。 */
    const val MAX_SCALE: Float = 4f

    /** これだけ下へ引っぱってから指を離したら閉じる（dp。iOS の 120pt）。 */
    const val DISMISS_DISTANCE: Float = 120f

    /** 引っぱりが短くても、指を離したときの勢いで、ここまで進みそうなら閉じる（dp。iOS の 240pt）。 */
    const val DISMISS_PREDICTED_DISTANCE: Float = 240f

    /** 引っぱっている間に写真を縮めていく距離（dp。ここまで引くと一番小さくなり、それより先は縮めない。iOS の 400pt）。 */
    const val DISMISS_SHRINK_DISTANCE: Float = 400f

    /** 引っぱっている間の、一番小さい大きさ（等倍に掛ける。iOS の 0.85 = 85%）。 */
    const val DISMISS_MIN_SCALE: Float = 0.85f

    /**
     * 指を離した後に止まるまでの縦の動きを、離したときの速さから見積もるための秒数。
     *
     * iOS の `DragGesture` は `predictedEndTranslation`（勢いから見積もった、止まるまでの量）を OS が渡すが、Android には無いので、
     * 速さ（dp/秒）にこの秒数を掛けて足して作る。0.25 は iOS の見積もりの正確な式が公開されていないため、速さ 960dp/秒の
     * 払い（さっと払う操作）が、短い引っぱり 0〜10dp でも 240dp 先に届く（＝閉じる）値として選んだ近似。
     */
    const val PREDICTION_SECONDS: Float = 0.25f

    /** 縦横比が分からない写真が混ざっていて、比を 1 つも出せないときの詳細の枠の比（iOS の `ratios.min() ?? 1.0`）。 */
    const val FALLBACK_CAROUSEL_ASPECT_RATIO: Float = 1f

    /**
     * 詳細の枠の比の下限と上限（iOS には無い、Android だけの範囲）。幅と高さは投稿の文書の値なので、画面に置ける範囲に収めてから枠に渡す。
     * 普通のパノラマは範囲の中なので見え方は変わらない。範囲の外でも、写真は枠の中に収めて出すので切れない（余白が付くだけ）。
     */
    const val MIN_CAROUSEL_ASPECT_RATIO: Float = 0.2f
    const val MAX_CAROUSEL_ASPECT_RATIO: Float = 10f

    // MARK: - ドラッグの使い道

    /** 指のドラッグを何に使うか。 */
    enum class DragMode {
        /** 大きくしている写真をずらす。 */
        PAN,

        /** 下へ引っぱって閉じる。 */
        DISMISS,

        /** 何もしない（等倍でピンチしている最中。2 本の指が下へ動いただけで閉じてしまわないようにする）。 */
        IGNORE,
    }

    /** 拡大率を、下限（等倍）と上限（4 倍）の中に収める。 */
    fun clampedScale(scale: Float): Float = min(max(scale, MIN_SCALE), MAX_SCALE)

    /**
     * 今のドラッグを何に使うかを決める。
     *
     * - 大きくしている（等倍より大きい）→ ずらす（ピンチ中でも、指の動きに写真がついてくるほうが自然なので、ずらす）
     * - 等倍でピンチの最中 → 何もしない（2 本の指の動きを「閉じる引っぱり」と取り違えない）
     * - 等倍 → 下へ引っぱって閉じる
     *
     * @param scale 確定している拡大率（ピンチ中の変化は掛けない値）
     * @param isPinching ピンチの最中か（Android では 2 本以上の指が触れている間）
     */
    fun dragMode(scale: Float, isPinching: Boolean): DragMode {
        if (scale > MIN_SCALE) return DragMode.PAN
        return if (isPinching) DragMode.IGNORE else DragMode.DISMISS
    }

    // MARK: - 大きさ

    /**
     * 写真の縦横比（幅 ÷ 高さ）を出す。
     *
     * 幅か高さが無い（null）・0 以下のときは比を出せないので null を返す（0 で割ると無限大になり、写真の枠が壊れるため）。
     * iOS の `aspectRatio(width:height:)` は Int だが、Android の画像の幅と高さは欠けうる（`Long?`）ので null も受ける。
     */
    fun aspectRatio(width: Long?, height: Long?): Float? {
        if (width == null || height == null || width <= 0L || height <= 0L) return null
        return width.toFloat() / height.toFloat()
    }

    /**
     * 詳細の写真の並び全体の縦横比（幅 ÷ 高さ）。写真のうち一番縦長の比（＝一番小さい比）に枠の高さを合わせるので、
     * 縦長・横長が混ざっていても、どの写真も切れずに収まる（iOS の HomeView `carouselAspectRatio`）。
     *
     * 比を出せない写真（[aspectRatio] が null）は数えず、1 枚も出せないときは [FALLBACK_CAROUSEL_ASPECT_RATIO]（1.0）にする。
     *
     * @param ratios 写真ごとの比（[aspectRatio] の答え。出せなければ null）
     */
    fun carouselAspectRatio(ratios: List<Float?>): Float =
        (ratios.filterNotNull().minOrNull() ?: FALLBACK_CAROUSEL_ASPECT_RATIO)
            .coerceIn(MIN_CAROUSEL_ASPECT_RATIO, MAX_CAROUSEL_ASPECT_RATIO)

    /**
     * 写真を、入れ物（画面）の中に全体が収まる一番大きな大きさにする（aspect fit）。
     *
     * - 写真のほうが入れ物より横長 → 幅を入れ物に合わせ、高さを比から決める
     * - 写真のほうが入れ物より縦長（または同じ比）→ 高さを入れ物に合わせ、幅を比から決める
     * - 縦横比が分からない（null）・入れ物の大きさが 0 以下 → 入れ物の大きさのまま（中の画像は `ContentScale.Fit` で収める）
     *
     * 向きが変われば入れ物の大きさが変わるので、答えも変わる（回転したら計算し直す）。
     */
    fun fittedSize(aspectRatio: Float?, container: ViewerSize): ViewerSize {
        if (aspectRatio == null || aspectRatio <= 0f || container.width <= 0f || container.height <= 0f) return container
        val containerRatio = container.width / container.height
        return if (aspectRatio > containerRatio) {
            // 入れ物より横長: 幅いっぱい（上下に黒い余白ができる）
            ViewerSize(container.width, container.width / aspectRatio)
        } else {
            // 入れ物より縦長（または同じ比）: 高さいっぱい（左右に黒い余白ができる）
            ViewerSize(container.height * aspectRatio, container.height)
        }
    }

    // MARK: - ずらし

    /**
     * ずらしの量を、写真の端が画面の内側へ入りこまない範囲に収める。
     *
     * 写真は画面のまん中を中心に大きくなるので、片側にはみ出している長さは
     * 「(写真の大きさ × 拡大率 − 画面の大きさ) ÷ 2」。これが片側にずらせる上限になる。
     * はみ出していない向き（写真のほうが小さい）は上限が 0＝その向きにはずらさない。
     * 等倍のときは、写真が画面に収まっているので、どちらの向きにもずらさない（0 になる）。
     *
     * @param content 等倍のときの写真の大きさ（[fittedSize] の答え）
     * @param container 入れ物（画面）の大きさ
     */
    fun clampedOffset(offset: ViewerOffset, scale: Float, content: ViewerSize, container: ViewerSize): ViewerOffset {
        val maxX = max(0f, (content.width * scale - container.width) / 2f)
        val maxY = max(0f, (content.height * scale - container.height) / 2f)
        return ViewerOffset(
            // 上限が 0 の向きは -0.0 になりうるので、0 を足して 0.0 にそろえる（data class の比較では -0.0 と 0.0 が別の値になる）
            x = min(max(offset.x, -maxX), maxX) + 0f,
            y = min(max(offset.y, -maxY), maxY) + 0f,
        )
    }

    // MARK: - 下へ引っぱって閉じる

    /**
     * 指を離したときに閉じるかどうか。
     *
     * - 下へ 120dp 以上引っぱっていたら閉じる
     * - 引っぱりが短くても、下向きで、離したときの勢いで 240dp 先まで進みそうなら閉じる（さっと払う操作）
     * - 上へ引っぱったときは閉じない（下向きだけ。上へ払っても閉じない）
     *
     * @param translationHeight 指を離したときの縦の引っぱりの量（dp。下が正）
     * @param predictedEndTranslationHeight 勢いから見積もった、止まるまでの縦の量（dp。下が正。[predictedEndTranslation] で作る）
     */
    fun shouldDismiss(translationHeight: Float, predictedEndTranslationHeight: Float): Boolean =
        translationHeight >= DISMISS_DISTANCE ||
            (translationHeight > 0f && predictedEndTranslationHeight >= DISMISS_PREDICTED_DISTANCE)

    /**
     * 離したときの速さから、止まるまでの量を見積もる（iOS の `predictedEndTranslation` の代わり。[PREDICTION_SECONDS] を参照）。
     *
     * @param translation 離したときの引っぱりの量（dp）
     * @param velocity 離したときの速さ（dp/秒）
     */
    fun predictedEndTranslation(translation: Float, velocity: Float): Float = translation + velocity * PREDICTION_SECONDS

    /**
     * 下へ引っぱっている間の写真の大きさ（等倍に掛ける）。
     *
     * 引っぱるほど少しずつ小さくして、「このまま離すと閉じる」ことが見て分かるようにする。
     * 0dp で 1（そのまま）、400dp で 0.85 になるまでまっすぐ小さくし、それより先は 0.85 のまま。
     * 上へ引っぱったときは小さくしない（1 のまま）。
     *
     * @param translationHeight 縦の引っぱりの量（dp。下が正）
     */
    fun dismissDragScale(translationHeight: Float): Float {
        val progress = min(max(translationHeight, 0f), DISMISS_SHRINK_DISTANCE) / DISMISS_SHRINK_DISTANCE
        return 1f - (1f - DISMISS_MIN_SCALE) * progress
    }
}
