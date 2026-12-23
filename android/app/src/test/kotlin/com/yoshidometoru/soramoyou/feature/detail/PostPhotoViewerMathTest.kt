// ⭐️ 投稿詳細の写真の並びと全画面ビューアの計算の単体テスト
package com.yoshidometoru.soramoyou.feature.detail

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 期待値の出どころ：
 * - ビューアの計算（拡大率・ドラッグの使い道・縦横比・収まる大きさ・ずらしの上限・閉じる条件・縮み）は、iOS のテスト
 *   `SoramoyouTests/PostPhotoViewerMathTests.swift` の値をそのまま写している（pt は dp に読み替え。値は同じ）
 * - 詳細の枠の比（[PostPhotoViewerMath.carouselAspectRatio]）は、iOS の `HomeView.swift` の `carouselAspectRatio`
 *   （比の最小・1 枚も出せなければ 1.0）の式から、手で出した値。iOS にこの式のテストは無い
 * - 勢いからの見積もり（[PostPhotoViewerMath.predictedEndTranslation]）は Android だけの近似（iOS は OS が値を渡す）。
 *   式の値（速さ × 0.25 秒を足す）を手で出して固定し、iOS の「さっと払うと閉じる」の例（引っぱり 50・見積もり 300）に届く速さを確かめる
 *
 * ⚠️ 期待値は 1 つずつ直に書く（実装の式から期待値を作って比べると、式が間違っていても緑になる）。
 * ⚠️ 「等倍は 0」は、0 でないずらしを入れて 0 が返ることを見る。0 を入れて 0 を確かめると、入力をそのまま返すだけの実装でも緑になる。
 * ⚠️ 「上へ引いても閉じない」は、向きを見ない実装（絶対値で長さだけを見る）だと赤になる値にしてある。
 */
class PostPhotoViewerMathTest {

    // MARK: - 拡大率

    @Test
    fun `拡大率は1から4倍に収める`() {
        assertEquals(1f, PostPhotoViewerMath.clampedScale(0.5f))
        assertEquals(2.5f, PostPhotoViewerMath.clampedScale(2.5f))
        assertEquals(4f, PostPhotoViewerMath.clampedScale(6f))
    }

    // MARK: - ドラッグの使い道

    @Test
    fun `大きくしていればずらし、等倍でピンチ中は何もせず、等倍なら閉じる引っぱり`() {
        assertEquals(PostPhotoViewerMath.DragMode.PAN, PostPhotoViewerMath.dragMode(scale = 2f, isPinching = false))
        assertEquals(PostPhotoViewerMath.DragMode.PAN, PostPhotoViewerMath.dragMode(scale = 2f, isPinching = true))
        assertEquals(PostPhotoViewerMath.DragMode.IGNORE, PostPhotoViewerMath.dragMode(scale = 1f, isPinching = true))
        assertEquals(PostPhotoViewerMath.DragMode.DISMISS, PostPhotoViewerMath.dragMode(scale = 1f, isPinching = false))
    }

    // MARK: - 縦横比

    @Test
    fun `縦横比は幅割る高さで、幅か高さが無いか0以下なら出さない`() {
        assertEquals(0.75f, PostPhotoViewerMath.aspectRatio(3000L, 4000L))
        assertNull(PostPhotoViewerMath.aspectRatio(0L, 4000L))
        assertNull(PostPhotoViewerMath.aspectRatio(3000L, 0L))
        // Android だけ：画像の幅と高さが読めない（null）・負の値の場合も出さない
        assertNull(PostPhotoViewerMath.aspectRatio(null, 4000L))
        assertNull(PostPhotoViewerMath.aspectRatio(3000L, null))
        assertNull(PostPhotoViewerMath.aspectRatio(-3000L, 4000L))
    }

    @Test
    fun `詳細の枠の比は一番縦長の写真の比で、出せない写真は数えず、1枚も出せなければ1`() {
        // 縦長 0.75 と横長 1.333…が混ざる → 小さいほう（縦長）に合わせて、どちらも切れない
        assertEquals(0.75f, PostPhotoViewerMath.carouselAspectRatio(listOf(0.75f, 4f / 3f)))
        // 1 枚だけならその比
        assertEquals(2f, PostPhotoViewerMath.carouselAspectRatio(listOf(2f)))
        // 比を出せない写真（null）は数えない：0.5 と null と 2.0 → 0.5
        assertEquals(0.5f, PostPhotoViewerMath.carouselAspectRatio(listOf(null, 0.5f, 2f)))
        // 1 枚も出せない・空 → 1.0
        assertEquals(1f, PostPhotoViewerMath.carouselAspectRatio(listOf(null, null)))
        assertEquals(1f, PostPhotoViewerMath.carouselAspectRatio(emptyList()))
    }

    @Test
    fun `詳細の枠の比は、置ける範囲に収める`() {
        // 幅と高さは投稿の文書の値で、実物の写真と合っている保証が無い。範囲の端と、範囲の外の両側を見る
        val tall = PostPhotoViewerMath.aspectRatio(1L, Long.MAX_VALUE)
        val wide = PostPhotoViewerMath.aspectRatio(Long.MAX_VALUE, 1L)
        assertEquals(0.2f, PostPhotoViewerMath.carouselAspectRatio(listOf(tall)))
        assertEquals(10f, PostPhotoViewerMath.carouselAspectRatio(listOf(wide)))
        assertEquals(0.2f, PostPhotoViewerMath.carouselAspectRatio(listOf(tall, 1.5f)))
        // 普通のパノラマ（横 6 倍・縦 4 倍）は、そのままの比で出す
        assertEquals(6f, PostPhotoViewerMath.carouselAspectRatio(listOf(6f)))
        assertEquals(0.25f, PostPhotoViewerMath.carouselAspectRatio(listOf(0.25f)))
    }

    // MARK: - 収まる大きさ

    @Test
    fun `写真は縦向きの画面でも横向きの画面でも、全体が収まる一番大きな大きさになる`() {
        // 縦長の写真（0.75）を縦長の画面（400×800）に → 幅いっぱい
        val portraitInPortrait = PostPhotoViewerMath.fittedSize(0.75f, ViewerSize(400f, 800f))
        assertEquals(400f, portraitInPortrait.width, 0.01f)
        assertEquals(533.33f, portraitInPortrait.height, 0.01f)

        // 縦長の写真（0.75）を横長の画面（800×400）に → 高さいっぱい
        val portraitInLandscape = PostPhotoViewerMath.fittedSize(0.75f, ViewerSize(800f, 400f))
        assertEquals(300f, portraitInLandscape.width, 0.01f)
        assertEquals(400f, portraitInLandscape.height, 0.01f)

        // 横長の写真（2.0）を縦長の画面（400×800）に → 幅いっぱい
        val landscapeInPortrait = PostPhotoViewerMath.fittedSize(2f, ViewerSize(400f, 800f))
        assertEquals(400f, landscapeInPortrait.width, 0.01f)
        assertEquals(200f, landscapeInPortrait.height, 0.01f)

        // 比が分からない → 入れ物の大きさのまま
        assertEquals(ViewerSize(400f, 800f), PostPhotoViewerMath.fittedSize(null, ViewerSize(400f, 800f)))
    }

    // MARK: - ずらしの上限

    @Test
    fun `等倍のときは、0でないずらしを入れてもどちらの向きにもずらさない`() {
        val result = PostPhotoViewerMath.clampedOffset(
            ViewerOffset(50f, 50f),
            scale = 1f,
            content = ViewerSize(400f, 200f),
            container = ViewerSize(400f, 800f),
        )
        assertEquals(ViewerOffset(0f, 0f), result)
    }

    @Test
    fun `2倍では、横は片側200で止まり、縦ははみ出していないので0`() {
        // 写真 400×200 → 800×400・画面 400×800
        assertEquals(
            ViewerOffset(200f, 0f),
            PostPhotoViewerMath.clampedOffset(ViewerOffset(250f, 30f), 2f, ViewerSize(400f, 200f), ViewerSize(400f, 800f)),
        )
        assertEquals(
            ViewerOffset(-200f, 0f),
            PostPhotoViewerMath.clampedOffset(ViewerOffset(-250f, -30f), 2f, ViewerSize(400f, 200f), ViewerSize(400f, 800f)),
        )
    }

    @Test
    fun `上限の内側のずらしはそのまま`() {
        assertEquals(
            ViewerOffset(100f, 0f),
            PostPhotoViewerMath.clampedOffset(ViewerOffset(100f, 0f), 2f, ViewerSize(400f, 200f), ViewerSize(400f, 800f)),
        )
    }

    // MARK: - 閉じるかどうか

    @Test
    fun `下へ120以上引っぱって離したら閉じる`() {
        assertTrue(PostPhotoViewerMath.shouldDismiss(130f, 130f))
        // ちょうど 120 も閉じる（iOS の >=）。119 は閉じない（勢いも無い）
        assertTrue(PostPhotoViewerMath.shouldDismiss(120f, 120f))
        assertFalse(PostPhotoViewerMath.shouldDismiss(119f, 119f))
    }

    @Test
    fun `引っぱりが短くても下への勢いで240先まで進みそうなら閉じる`() {
        assertTrue(PostPhotoViewerMath.shouldDismiss(50f, 300f))
        assertTrue(PostPhotoViewerMath.shouldDismiss(50f, 240f))
        assertFalse(PostPhotoViewerMath.shouldDismiss(50f, 239f))
    }

    @Test
    fun `引っぱりが短く勢いも足りなければ閉じない`() {
        assertFalse(PostPhotoViewerMath.shouldDismiss(50f, 100f))
    }

    @Test
    fun `上へ引っぱったら長くても閉じない`() {
        assertFalse(PostPhotoViewerMath.shouldDismiss(-200f, -400f))
        // 引っぱりが 0 のまま、勢いだけが大きい（下向きの動きが無い）ときも閉じない
        assertFalse(PostPhotoViewerMath.shouldDismiss(0f, 500f))
    }

    @Test
    fun `勢いの見積もりは、引っぱりに速さと0・25秒の積を足す`() {
        // 手で出した値：50 + 800 × 0.25 = 250、−50 + (−400) × 0.25 = −150、速さ 0 なら引っぱりのまま
        assertEquals(250f, PostPhotoViewerMath.predictedEndTranslation(50f, 800f), 0.001f)
        assertEquals(-150f, PostPhotoViewerMath.predictedEndTranslation(-50f, -400f), 0.001f)
        assertEquals(30f, PostPhotoViewerMath.predictedEndTranslation(30f, 0f), 0.001f)
        // さっと払う（引っぱり 50・速さ 800dp/秒）と閉じる。ゆっくり引く（速さ 200dp/秒）と閉じない
        assertTrue(PostPhotoViewerMath.shouldDismiss(50f, PostPhotoViewerMath.predictedEndTranslation(50f, 800f)))
        assertFalse(PostPhotoViewerMath.shouldDismiss(50f, PostPhotoViewerMath.predictedEndTranslation(50f, 200f)))
    }

    // MARK: - 引っぱり中の縮み

    @Test
    fun `引っぱり中の縮みは0で1、200で0・925、400で0・85、それより先も0・85、上へなら1`() {
        assertEquals(1f, PostPhotoViewerMath.dismissDragScale(0f), 0.0001f)
        assertEquals(0.925f, PostPhotoViewerMath.dismissDragScale(200f), 0.0001f)
        assertEquals(0.85f, PostPhotoViewerMath.dismissDragScale(400f), 0.0001f)
        assertEquals(0.85f, PostPhotoViewerMath.dismissDragScale(800f), 0.0001f)
        assertEquals(1f, PostPhotoViewerMath.dismissDragScale(-100f), 0.0001f)
    }
}
