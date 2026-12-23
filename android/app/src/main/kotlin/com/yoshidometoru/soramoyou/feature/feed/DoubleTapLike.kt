// ⭐️ ホームのカードの写真を 2 回押すと、いいねが付く（iOS の HomeView の addLikeFromDoubleTap・doubleTapHeart・PostCardPhotoTapModifier の写し）
package com.yoshidometoru.soramoyou.feature.feed

import android.provider.Settings
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.ui.theme.LocalSkyPalette
import kotlinx.coroutines.delay

/** ハートを見せておく長さ。iOS の showDoubleTapHeart の 700_000_000 ns と同じ。 */
internal const val DOUBLE_TAP_HEART_VISIBLE_MILLIS = 700L

/** ハートが出始めるときの大きさの割合。iOS の doubleTapHeart の scaleEffect の 0.5 と同じ。 */
internal const val DOUBLE_TAP_HEART_START_SCALE = 0.5f

/** 2 回押したときにいいねを付けるかどうか。 */
internal enum class DoubleTapLikeAction {
    /** いいねを付ける（まだ付いていない）。 */
    ADD_LIKE,

    /** 何もしない（もう付いている）。 */
    NONE,
}

/**
 * 2 回押したときの判定。「付けるだけ」で、もう付いていたら外さない（iOS の addLikeFromDoubleTap の `guard !isLiked`）。
 * 外さないのは、2 回押しを重ねても「付けた→外れた」にならないようにするため。
 *
 * @param isLiked 押した瞬間のいいね済みの値（古い値を掴まない呼び出しは [doubleTapLikePhoto] が担う）。
 */
internal fun doubleTapLikeAction(isLiked: Boolean): DoubleTapLikeAction =
    if (isLiked) DoubleTapLikeAction.NONE else DoubleTapLikeAction.ADD_LIKE

/**
 * 写真を 2 回押したときの処理の順番。ハートは付いている投稿でも毎回出す（受け付けたことを返す。iOS の handleDoubleTapLike と同じ）。
 * いいねは [doubleTapLikeAction] が ADD_LIKE のときだけ、既存の [onToggleLike]（いいねの通り道）を呼ぶ。
 */
internal fun handleDoubleTap(isLiked: Boolean, onToggleLike: () -> Unit, onShowHeart: () -> Unit) {
    onShowHeart()
    if (doubleTapLikeAction(isLiked) == DoubleTapLikeAction.ADD_LIKE) onToggleLike()
}

/** 端末のアニメーションを切っているか（開発者向けオプションの「アニメーター動作の長さ」が 0 倍）。切っているときはハートを拡大しない。 */
internal fun isMotionReduced(animatorDurationScale: Float): Boolean = animatorDurationScale == 0f

/** ハートの大きさの割合。動きを減らすときは、いつも等倍（薄く出て消えるだけ）。iOS の `reduceMotion || visible ? 1 : 0.5`。 */
internal fun doubleTapHeartScale(visible: Boolean, reduceMotion: Boolean): Float =
    if (reduceMotion || visible) 1f else DOUBLE_TAP_HEART_START_SCALE

/** ハートの濃さ。見せている間だけ 1。 */
internal fun doubleTapHeartAlpha(visible: Boolean): Float = if (visible) 1f else 0f

/**
 * 写真の 1 回押し（詳細を開く）と 2 回押し（いいね）を見分ける押し方を付ける。
 *
 * - [enabled] が false（いいねの書き込みが無効なビルド）のときは何も付けない。写真は今までどおり、カード全体の clickable が
 *   1 回で即開く（2 回押しを待つ遅れを出さない）
 * - 付けるときは、1 回押しは 2 回目が来ないと確かめてから確定する（iOS の exclusively(before:) と同じ。少し遅れる）
 * - pointerInput は読み上げの項目を足さないので、写真が別の押せる物として読まれない（カードは今までの 1 つの押せる塊のまま）。
 *   TalkBack でのいいねは LikeButton が担う
 * - 押した瞬間の最新の値を使うため、[isLiked]・[onClick]・[onToggleLike] は rememberUpdatedState 越しに読む
 *   （pointerInput は 1 度だけ作るので、そのまま掴むと古い値で判定してしまう）
 *
 * @param onShowHeart 2 回押したときに、ハートを出す合図を進める処理。
 */
@Composable
internal fun Modifier.doubleTapLikePhoto(
    enabled: Boolean,
    isLiked: Boolean,
    onClick: () -> Unit,
    onToggleLike: () -> Unit,
    onShowHeart: () -> Unit,
): Modifier {
    val latestIsLiked by rememberUpdatedState(isLiked)
    val latestOnClick by rememberUpdatedState(onClick)
    val latestOnToggleLike by rememberUpdatedState(onToggleLike)
    val latestOnShowHeart by rememberUpdatedState(onShowHeart)
    if (!enabled) return this
    return pointerInput(Unit) {
        detectTapGestures(
            onTap = { latestOnClick() },
            onDoubleTap = { handleDoubleTap(latestIsLiked, latestOnToggleLike, latestOnShowHeart) },
        )
    }
}

/**
 * 2 回押しで写真の中央に出る白いハート。[trigger] が増えるたびに出して、[DOUBLE_TAP_HEART_VISIBLE_MILLIS] 後に消す
 * （続けて押したときは、前の「消す」予約を取り消して最後の分だけが消す。iOS の doubleTapHeartToken と同じ）。
 *
 * - 押せる邪魔をしない（押す処理を持たない）・読み上げに出さない
 * - 端末のアニメーションを切っているときは拡大せず、薄く出て消えるだけ
 * - 明るい空の上でも見えるよう、白いハートの下に、写真の札と同じ黒い面の色のハートを少しずらして敷く（iOS は影）
 */
@Composable
internal fun BoxScope.DoubleTapHeart(trigger: Int) {
    val context = LocalContext.current
    var visible by remember { mutableStateOf(false) }
    var reduceMotion by remember { mutableStateOf(false) }
    LaunchedEffect(trigger) {
        if (trigger == 0) return@LaunchedEffect
        // 押した時点の設定を読む（設定を変えた直後の押し方にも追従する）
        reduceMotion = isMotionReduced(
            Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f),
        )
        visible = true
        delay(DOUBLE_TAP_HEART_VISIBLE_MILLIS)
        visible = false
    }
    val scale by animateFloatAsState(
        targetValue = doubleTapHeartScale(visible, reduceMotion),
        animationSpec = spring(dampingRatio = Spring.DampingRatioMediumBouncy),
        label = "doubleTapHeartScale",
    )
    val alpha by animateFloatAsState(
        targetValue = doubleTapHeartAlpha(visible),
        animationSpec = tween(durationMillis = if (visible) 150 else 300),
        label = "doubleTapHeartAlpha",
    )
    if (alpha <= 0f) return
    val shadowColor = LocalSkyPalette.current.photoBadge.scrim
    Box(
        modifier = Modifier
            .align(Alignment.Center)
            .graphicsLayer {
                this.alpha = alpha
                scaleX = scale
                scaleY = scale
            }
            // 読み上げに出さない
            .clearAndSetSemantics { },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = DoubleTapHeartIcon,
            contentDescription = null,
            tint = shadowColor,
            modifier = Modifier.size(DOUBLE_TAP_HEART_SHADOW_SIZE).offset(y = 2.dp),
        )
        Icon(
            imageVector = DoubleTapHeartIcon,
            contentDescription = null,
            tint = Color.White,
            modifier = Modifier.size(DOUBLE_TAP_HEART_SIZE),
        )
    }
}

/** ハートの大きさ。iOS の font size 80 と同じ値。 */
private val DOUBLE_TAP_HEART_SIZE = 80.dp

/** 下に敷くハートは、縁として見えるよう一回り大きくする。 */
private val DOUBLE_TAP_HEART_SHADOW_SIZE = 86.dp

/** 塗りつぶしのハート。形は LikeButton の HeartFilled（Material Icons の Favorite）と同じ。あちらは非公開なので書き写している。 */
private val DoubleTapHeartIcon: ImageVector =
    ImageVector.Builder(
        name = "DoubleTapHeart",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).addPath(
        pathData = addPathNodes(
            "M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09" +
                "C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z",
        ),
        fill = SolidColor(Color.Black),
    ).build()
