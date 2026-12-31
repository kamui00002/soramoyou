// ⭐️ お気に入りの共有の部品の置き場。読み書きと状態の置き場を、最初に使うときに 1 つだけ作る（android-favorites 要件 2・7.6）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.WriteCapability
import com.yoshidometoru.soramoyou.di.AppContainer

/**
 * お気に入りの共有の部品。[AppContainer] が最初に使うときに 1 つだけ作る。
 *
 * ⚠️ [shownPosts] は、お気に入りの書き込みが無効なビルドでも画面から呼ばれる。だから、読み書きの部品と状態の置き場はここでは作らず、
 * 最初に使うときに作る。
 *
 * @param container 共有の部品の置き場。
 */
class FavoritesParts(container: AppContainer) {

    /** お気に入りの読み書き。 */
    val repository: FavoriteRepository by lazy {
        DefaultFavoriteRepository(
            gateway = container.firestoreWriteGateway,
            reader = container.firestoreReader,
            postReader = container.postDocumentReader,
            analytics = container.analytics,
            currentUid = container.currentUid,
            isOnline = { container.networkMonitor.isOnline.value },
            // 文書の場所には uid と投稿の ID が入るので、コレクションの名前だけを渡す
            reportUnreadable = { reason -> container.reportUnreadableDocument("favorites", reason) },
        )
    }

    /** 保存の状態。作った時点で sessionManager へ登録し、ログアウトで捨てる。 */
    val states: FavoriteStateStore by lazy {
        DefaultFavoriteStateStore(repository, container.analytics, container.currentUid, container.sessionManager)
    }

    /** 表示した投稿が保存済みかを確かめる口。 */
    val shownPosts: ShownPostsListener =
        favoriteShownPosts(isEnabled = { container.writeGate.isEnabled(WriteCapability.FAVORITE) }, states = { states })
}

/** 読んだ 1 ページの投稿だけを 1 回確かめる口。お気に入りが無効なビルドでは [states] に触れず、何も読まない。 */
internal fun favoriteShownPosts(isEnabled: () -> Boolean, states: () -> FavoriteStateStore): ShownPostsListener =
    ShownPostsListener { postIds -> if (isEnabled()) states().refresh(postIds) }
