// ⭐️ 投稿を 1 ページ読むたびの知らせの口（組4 の土台。お気に入りが、保存済みかを確かめるのに使う）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.PostId

/** 表示する投稿を 1 ページ読むたびに、いいねの確認と並べて呼ぶ。失敗の記録は中で済ませ、例外を投げない。 */
fun interface ShownPostsListener {
    suspend fun onShown(postIds: List<PostId>)

    companion object {
        /** 何もしない。 */
        val NONE = ShownPostsListener { }
    }
}
