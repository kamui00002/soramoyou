// ⭐️ 投稿詳細に差し込む、写真の保存と共有の口の型（android-photo-save-share）
package com.yoshidometoru.soramoyou.feature.detail

import androidx.compose.runtime.Composable

/**
 * 投稿詳細に差し込む、写真の保存と共有。
 *
 * @property menuItems 「…」のメニューの先頭に置く項目。受け取る関数でメニューを閉じる。写真が見えていなければ null。
 * @property progress 戻るの行の下に出す、進み具合の案内。
 * @property overlay 選ぶダイアログと結果の知らせ。画面に 1 つだけ置く。
 * @property onPhotoShown 見ている写真の番号が変わったときに呼ぶ。
 */
class PostPhotoExportSlot(
    val menuItems: (@Composable (closeMenu: () -> Unit) -> Unit)?,
    val progress: @Composable () -> Unit,
    val overlay: @Composable () -> Unit,
    val onPhotoShown: (Int) -> Unit,
)
