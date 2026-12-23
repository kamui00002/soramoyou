// ⭐️ パスワード欄の右端に置く、見せる/隠すの切り替え（目のマーク）（ログイン・新規登録）
package com.yoshidometoru.soramoyou.ui.component

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import com.yoshidometoru.soramoyou.R

/**
 * パスワード欄の右端に置く、見せる/隠すの切り替えのボタン。iOS の `GlassInputField`（SkyBackgroundView.swift）の
 * 目のマーク（隠れているときは eye.fill、見えているときは eye.slash.fill）を写す。
 *
 * - 押すと何が起こるかを TalkBack に読ませる。隠れているときは「パスワードを表示」、見えているときは「パスワードを隠す」
 *   （アイコンの絵ではなく、押した結果を言う。説明は [IconOnlyButton] が必ず受け取る）
 * - ボタンの大きさは [IconOnlyButton]（Material 3 の IconButton）のままで、押せる範囲は 48dp 以上になる。
 *   アイコンは文字ではないので、文字を 200% にしても欄からはみ出さない
 * - 見えているかどうかの状態は、呼び出し側が remember で持つ。ここでは持たない（画面を作り直したら隠すに戻す）
 * - 色は指定しない。入力欄の右端のアイコンの色（Material 3 の既定の役）がそのまま入る
 *
 * @param visible パスワードが今見えているか
 * @param onToggle 押したときの処理（呼び出し側が見える/隠すを反転する）
 * @param enabled 押せるか。入力欄が押せないときに合わせて false にする
 */
@Composable
fun PasswordVisibilityToggle(
    visible: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    IconOnlyButton(
        imageVector = if (visible) EyeSlash else Eye,
        contentDescription = stringResource(if (visible) R.string.password_hide else R.string.password_show),
        onClick = onToggle,
        modifier = modifier,
        enabled = enabled,
    )
}

/**
 * パスワード欄の見せ方の変換。隠すときは黒丸にし、見せるときは入力した文字そのままにする。
 *
 * キーボードの種類（KeyboardType.Password）はこれとは別に、見えている間も呼び出し側が Password のままにする
 * （予測変換にパスワードを覚えさせないため）。ここで変えるのは表示だけで、入力の値とカーソルには触れない。
 */
fun passwordVisualTransformation(visible: Boolean): VisualTransformation =
    if (visible) VisualTransformation.None else PasswordVisualTransformation()

/**
 * 目のアイコン 2 つ。Material Icons の Visibility・VisibilityOff と同じ形（24×24 の座標）。
 * アイコンの部品（material-icons-core）は依存に含まれないので、依存を足さずに形だけを書く
 * （[LikeButton] のハートと同じ作り方）。色は [androidx.compose.material3.Icon] が今の色で塗り替える。
 */
private val Eye: ImageVector = eye(
    "Visibility",
    "M12,4.5C7,4.5 2.73,7.61 1,12c1.73,4.39 6,7.5 11,7.5s9.27,-3.11 11,-7.5c-1.73,-4.39 -6,-7.5 -11,-7.5z" +
        "M12,17c-2.76,0 -5,-2.24 -5,-5s2.24,-5 5,-5 5,2.24 5,5 -2.24,5 -5,5z" +
        "M12,9c-1.66,0 -3,1.34 -3,3s1.34,3 3,3 3,-1.34 3,-3 -1.34,-3 -3,-3z",
)

private val EyeSlash: ImageVector = eye(
    "VisibilityOff",
    "M12,7c2.76,0 5,2.24 5,5 0,0.65 -0.13,1.26 -0.36,1.83l2.92,2.92c1.51,-1.26 2.7,-2.89 3.43,-4.75" +
        "c-1.73,-4.39 -6,-7.5 -11,-7.5c-1.4,0 -2.74,0.25 -3.98,0.7l2.16,2.16C10.74,7.13 11.35,7 12,7z" +
        "M2,4.27l2.28,2.28 0.46,0.46C3.08,8.3 1.78,10.02 1,12c1.73,4.39 6,7.5 11,7.5 1.55,0 3.03,-0.3 4.38,-0.84" +
        "l0.42,0.42L19.73,22 21,20.73 3.27,3 2,4.27z" +
        "M7.53,9.8l1.55,1.55c-0.05,0.21 -0.08,0.43 -0.08,0.65 0,1.66 1.34,3 3,3 0.22,0 0.44,-0.03 0.65,-0.08" +
        "l1.55,1.55c-0.67,0.33 -1.41,0.53 -2.2,0.53 -2.76,0 -5,-2.24 -5,-5 0,-0.79 0.2,-1.53 0.53,-2.2z" +
        "M11.84,9.02l3.15,3.15 0.02,-0.16c0,-1.66 -1.34,-3 -3,-3l-0.17,0.01z",
)

private fun eye(name: String, pathData: String): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(pathData = addPathNodes(pathData), fill = SolidColor(Color.Black))
        .build()
