// ⭐️ 今日のおすすめの単体テストで共有する偽物と、投稿の組み立て
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.DailyPickView
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.repository.AuthorProfileCache
import com.yoshidometoru.soramoyou.data.repository.PostLookup
import com.yoshidometoru.soramoyou.data.repository.PostReadRepository
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** 投稿者 [owner] の、画像 1 枚の投稿。公開範囲は既定で公開（iOS の makePost と同じ。DailyPickViewModelTests.swift:746）。 */
internal fun testPost(id: String, owner: String, visibility: Visibility? = Visibility.PUBLIC, caption: String? = null): PostView = PostView(
    postId = PostId(id),
    userId = Uid(owner),
    images = listOf(PostImageView(url = "https://example.com/sky.jpg", thumbnail = null, width = 1024, height = 768, order = 0)),
    caption = caption,
    hashtags = null,
    visibility = visibility,
    likesCount = 0,
    createdAt = null,
    capturedAt = null,
    timeOfDay = null,
    skyType = null,
)

/** 鍵ごとの文書を返す偽物。読んだ鍵を順に残す。[errors] に鍵があれば、その鍵は読めない（通信の断）。 */
internal class FakeDailyPickReader : DailyPickReader {
    val picks = mutableMapOf<String, DailyPickView>()
    val errors = mutableMapOf<String, AppError>()
    val requested = mutableListOf<String>()

    /** 文書を読んだ直後（結果を返す前）に止める入口。null でなければ、それが終わるまで待つ。 */
    var gate: CompletableDeferred<Unit>? = null

    override suspend fun read(dateKey: String): AppResult<DailyPickView?> {
        requested += dateKey
        gate?.await()
        errors[dateKey]?.let { return AppResult.Err(it) }
        return AppResult.Ok(picks[dateKey])
    }

    /** [dateKey] の文書に候補 [ids] を入れる。 */
    fun put(dateKey: String, vararg ids: String) {
        picks[dateKey] = DailyPickView(dateKey, ids.map(::PostId))
    }
}

/**
 * 投稿 1 件の取得の偽物。[posts] に無い ID は削除済み（Deleted）。取った ID を順に残す。
 * [hold] した ID は、[release] するまで取得が終わらない（取得の途中に別の知らせが届く順序を作るため）。
 */
internal class FakeDailyPickPostRepository : PostReadRepository {
    val posts = mutableMapOf<String, PostView>()
    val transientFailures = mutableSetOf<String>()
    val noPermission = mutableSetOf<String>()
    val unreadable = mutableSetOf<String>()
    val requested = mutableListOf<String>()
    private val holds = mutableMapOf<String, CompletableDeferred<Unit>>()

    fun hold(id: String) {
        holds[id] = CompletableDeferred()
    }

    fun release(id: String) {
        holds.remove(id)?.complete(Unit)
    }

    fun isHolding(id: String): Boolean = holds[id]?.isCompleted == false

    override suspend fun fetch(postId: PostId): AppResult<PostLookup> {
        requested += postId.value
        holds[postId.value]?.await()
        val id = postId.value
        return when {
            id in transientFailures -> AppResult.Err(AppError.Network)
            id in noPermission -> AppResult.Ok(PostLookup.NoPermission)
            id in unreadable -> AppResult.Ok(PostLookup.Unreadable("test"))
            else -> AppResult.Ok(posts[id]?.let { PostLookup.Found(it) } ?: PostLookup.Deleted)
        }
    }
}

/**
 * 投稿者の表示の偽物。[names] にある uid は読めた名前、無い uid は本物と同じく代替の表示（Fallback）を入れる。
 * [gate] が null でなければ、それが終わるまで ensure が戻らない（名前を待つ間に知らせが届く順序を作るため）。
 */
internal class FakeDailyPickAuthors : AuthorProfileCache {
    private val state = MutableStateFlow<Map<Uid, AuthorDisplay>>(emptyMap())
    override val authors: StateFlow<Map<Uid, AuthorDisplay>> = state
    val names = mutableMapOf<String, AuthorDisplay>()
    val ensureCalls = mutableListOf<Set<Uid>>()
    var gate: CompletableDeferred<Unit>? = null

    override suspend fun ensure(uids: Set<Uid>) {
        ensureCalls += uids
        gate?.await()
        state.value = state.value + uids.associateWith { names[it.value] ?: AuthorDisplay.Fallback(photoUrl = null) }
    }
}
