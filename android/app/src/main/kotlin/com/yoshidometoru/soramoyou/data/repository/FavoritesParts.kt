// ⭐️ お気に入りの共有の部品の置き場（組4 の土台。中身はお気に入りの PR が足す）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.di.AppContainer

/**
 * お気に入りの共有の部品。[AppContainer] が最初に使うときに 1 つだけ作る。
 *
 * ⚠️ [shownPosts] は、お気に入りの書き込みが無効なビルドでも画面から呼ばれる。中身を足すときは、先頭で段階を確かめ、無効なら何も読まない。
 *
 * @param container 共有の部品の置き場（お気に入りの PR が、読み書きの部品をここから受け取る）。
 */
class FavoritesParts(container: AppContainer) {
    /** 表示した投稿が保存済みかを確かめる口。まだ中身が無いので、何もしない。 */
    val shownPosts: ShownPostsListener = ShownPostsListener.NONE
}
