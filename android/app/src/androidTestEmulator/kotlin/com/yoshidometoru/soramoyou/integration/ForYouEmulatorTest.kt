// ⭐️ 「あなた向け」の読み取りが、リポジトリの rules を通り、混ぜても抜けと重なりが無いことを確かめる結合テスト（Kiro android-for-you 9）
package com.yoshidometoru.soramoyou.integration

import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.SoramoyouApplication
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.repository.DefaultForYouRepository
import com.yoshidometoru.soramoyou.data.repository.ForYouCursor
import com.yoshidometoru.soramoyou.data.repository.ForYouMerger
import com.yoshidometoru.soramoyou.data.repository.ForYouStream
import com.yoshidometoru.soramoyou.data.repository.ForYouTagSource
import com.yoshidometoru.soramoyou.data.repository.ForYouTags
import com.yoshidometoru.soramoyou.data.repository.MergeMode
import com.yoshidometoru.soramoyou.data.repository.MergeResult
import com.yoshidometoru.soramoyou.data.repository.forYouStreamsOf
import com.yoshidometoru.soramoyou.di.AppContainer
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 実行の前に、開発機で `android/tools/start-firebase-emulators.sh` を起動しておく。
 * 複合インデックスが足りているかは、エミュレータでは分からない（無くても通る）。
 */
@RunWith(AndroidJUnit4::class)
class ForYouEmulatorTest {

    private val container: AppContainer =
        ApplicationProvider.getApplicationContext<SoramoyouApplication>().container

    private val repository by lazy {
        DefaultForYouRepository(container.firestoreReader, container.followRepository, container.postDocumentReader) { path, reason ->
            error("飛ばした投稿がある: $path $reason")
        }
    }

    @Before
    fun resetEmulator() = runBlocking {
        container.authRepository.signOut()
        EmulatorBackend.reset()
        EmulatorBackend.resetAuth()
    }

    @After
    fun signOut() = runBlocking {
        container.authRepository.signOut()
        Unit
    }

    /**
     * 35 人（2 本に分かれる）と 30 個のタグ（1 本）を混ぜる。投稿は 50 件で、3 ページになる。
     * 1 ページの終わり（20 件目）と 2 ページの終わり（40 件目）の前後は、どれも同じ日時にする。
     */
    @Test
    fun 三十人を超える人と三十個のタグを混ぜて_同じ日時がページの境目にあっても抜けも重なりも無い() = runBlocking {
        val me = createAccount()
        val people = List(35) { Uid("person-%02d".format(it)) }
        val tags = List(30) { "tag-%02d".format(it) }
        seedUser(me, tags)
        EmulatorBackend.seedMany("follows", people.map { "${me.value}_${it.value}" to follow(me, it) })

        val visible = List(50) { i ->
            val id = "p-%02d".format(i)
            val time = sameTimeAtEdges(i)
            // 3 つに 1 つずつ：人だけに当たる・タグだけに当たる・両方に当たる（2 本から届くので、重なりを除けているかが分かる）
            when (i % 3) {
                0 -> Seeded(id, people[i % people.size], tag = "other", time)
                1 -> Seeded(id, Uid("stranger"), tags[i % tags.size], time)
                else -> Seeded(id, people[(i * 2) % people.size], tags[i % tags.size], time)
            }
        }
        EmulatorBackend.seedMany("posts", visible.map { it.id to post(it, "public") })
        val hidden = listOf("followers", "private").flatMap { visibility ->
            listOf(
                "hidden-person-$visibility" to post(Seeded("x", people[0], "other", minute = 59), visibility),
                "hidden-tag-$visibility" to post(Seeded("x", Uid("stranger"), tags[0], minute = 59), visibility),
            )
        }
        EmulatorBackend.seedMany("posts", hidden)

        val setup = repository.prepare(me)
        assertEquals(people.toSet(), setup.followees.ok().toSet())
        assertEquals(ForYouTags(tags, ForYouTagSource.FOLLOWED), setup.tags.ok())
        val streams = forYouStreamsOf(setup.followees.ok(), tags)
        assertEquals(listOf(30, 5, 30), streams.map { if (it is ForYouStream.People) it.uids.size else (it as ForYouStream.Tags).tags.size })

        val pages = readAll(streams)
        assertEquals(listOf(20, 20, 10), pages.map { it.size })
        // 新しい順。同じ日時は ID の大きい順
        val expected = visible.sortedWith(compareByDescending<Seeded> { it.minute }.thenByDescending { it.id }).map { it.id }
        assertEquals(expected, pages.flatten())
    }

    private suspend fun readAll(streams: List<ForYouStream>): List<List<String>> {
        val merger = ForYouMerger(fetch = repository::page)
        val pages = mutableListOf<List<String>>()
        var cursor = ForYouCursor.startOf(streams)
        while (!cursor.ended) {
            check(pages.size < 10) { "終わらない" }
            val mode = if (pages.isEmpty()) MergeMode.HEAD else MergeMode.MORE
            val result = merger.advance(cursor, mode) { false }
            assertTrue("$result", result is MergeResult.Advanced && result.failures.isEmpty())
            result as MergeResult.Advanced
            if (result.posts.isNotEmpty()) pages += result.posts.map { it.postId.value }
            cursor = result.cursor
        }
        return pages
    }

    /** 新しいほど大きい分。17〜22 番目と 37〜42 番目は、それぞれ同じ分にする。 */
    private fun sameTimeAtEdges(index: Int): Int = 58 - when (index) {
        in 17..22 -> 17
        in 37..42 -> 37
        else -> index
    }

    private data class Seeded(val id: String, val author: Uid, val tag: String, val minute: Int)

    private fun post(seeded: Seeded, visibility: String): String =
        """"userId":{"stringValue":"${seeded.author.value}"},"visibility":{"stringValue":"$visibility"},""" +
            """"hashtags":{"arrayValue":{"values":[{"stringValue":"${seeded.tag}"}]}},""" +
            """"createdAt":{"timestampValue":"2026-10-14T00:%02d:00Z"},""".format(seeded.minute) +
            """"images":{"arrayValue":{"values":[{"mapValue":{"fields":{"url":{"stringValue":"$IMAGE_URL"},"order":{"integerValue":"0"}}}}]}}"""

    private fun follow(follower: Uid, followee: Uid): String =
        """"followerId":{"stringValue":"${follower.value}"},"followeeId":{"stringValue":"${followee.value}"},""" +
            """"createdAt":{"timestampValue":"2026-10-14T00:00:00Z"}"""

    private fun seedUser(uid: Uid, tags: List<String>) = EmulatorBackend.seed(
        "users", uid.value,
        """"id":{"stringValue":"${uid.value}"},"followedTags":{"arrayValue":{"values":[${tags.joinToString(",") { """{"stringValue":"$it"}""" }}]}}""",
    )

    private suspend fun createAccount(): Uid = container.authRepository.createEmailAccount("foryou@example.com", "pass1234").ok()

    private fun <T> AppResult<T>.ok(): T = (this as? AppResult.Ok)?.value ?: error("成功のはずが $this")

    private companion object {
        const val IMAGE_URL = "http://10.0.2.2:9199/v0/b/demo-soramoyou.appspot.com/o/a.jpg"
    }
}
