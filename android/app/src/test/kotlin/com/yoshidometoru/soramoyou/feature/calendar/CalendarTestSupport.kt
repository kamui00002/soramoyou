// ⭐️ カレンダーの単体テストで共有する偽物と、投稿・日時の組み立て
package com.yoshidometoru.soramoyou.feature.calendar

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.data.model.PostView
import kotlinx.coroutines.CompletableDeferred
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/** 日本の時間帯。iOS のテストは端末の暦（Calendar.current）で組み立てるので、ここでは 1 つに固定して再現できるようにする。 */
val TOKYO: ZoneId = ZoneId.of("Asia/Tokyo")

/** [zone] の [year]-[month]-[day] [hour]:00 の日時。iOS のテストの `date(_:_:_:hour:)` と同じ（既定は 12 時）。 */
fun at(year: Int, month: Int, day: Int, hour: Int = 12, zone: ZoneId = TOKYO): Instant =
    ZonedDateTime.of(year, month, day, hour, 0, 0, 0, zone).toInstant()

/** 暦日。 */
fun day(year: Int, month: Int, day: Int): LocalDate = LocalDate.of(year, month, day)

/** 画像 1 枚の投稿。[createdAt]・[capturedAt] が null なら、その日時は無い。 */
fun post(id: String, createdAt: Instant? = null, capturedAt: Instant? = null, caption: String? = null): PostView = PostView(
    postId = PostId(id),
    userId = Uid("me"),
    images = listOf(PostImageView(url = "https://example.com/$id.jpg", thumbnail = null, width = null, height = null, order = 0)),
    caption = caption,
    hashtags = null,
    visibility = null,
    likesCount = 0,
    createdAt = createdAt,
    capturedAt = capturedAt,
    timeOfDay = null,
    skyType = null,
)

/**
 * 自分の投稿の読み込みの偽物。呼ばれた uid を [calls] に残す。
 * [queued] に結果があればそれを先頭から返し、無ければ [pending] に待ちを足して、テストが complete するまで待つ。
 */
class FakeOwnCalendarPostsSource : OwnCalendarPostsSource {
    val calls = mutableListOf<Uid>()
    val queued = ArrayDeque<AppResult<List<PostView>>>()
    val pending = mutableListOf<CompletableDeferred<AppResult<List<PostView>>>>()

    override suspend fun load(uid: Uid): AppResult<List<PostView>> {
        calls += uid
        queued.removeFirstOrNull()?.let { return it }
        val waiting = CompletableDeferred<AppResult<List<PostView>>>()
        pending += waiting
        return waiting.await()
    }

    /** 待っている最後の読み込みに [result] を渡す。 */
    fun completeLast(result: AppResult<List<PostView>>) {
        pending.last().complete(result)
    }

    /** 待っている最後の読み込みに、投稿 [posts] を渡す。 */
    fun completeLast(vararg posts: PostView) = completeLast(AppResult.Ok(posts.toList()))
}
