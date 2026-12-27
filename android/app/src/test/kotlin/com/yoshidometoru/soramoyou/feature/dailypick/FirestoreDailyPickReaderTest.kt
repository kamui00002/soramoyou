// ⭐️ 今日のおすすめの文書の読み取り（FirestoreDailyPickReader）の単体テスト（iOS: Services/DailyPickService.swift の fetchDailyPick）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.data.model.DailyPickView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.ReadSource
import com.yoshidometoru.soramoyou.data.repository.FakeFirestoreReader
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 壊すと赤になる所（DailyPickReader.kt の FirestoreDailyPickReader）：
 * - 読む場所を `dailyPicks/{鍵}` 以外にする → 場所を見るテストが赤
 * - 取得元を SERVER に固定する → 既定のまま読むテストが赤（オフラインで前回の文書が見えなくなる）
 * - 読めなかった結果を Ok(null) にする → 失敗をそのまま返すテストが赤（今日の文書の失敗で前日に回ってしまう）
 * - 鍵が使えないときの守りを外す → 鍵が不正のテストが、例外で赤
 * - 壊れた文書を Ok(null) にしない → 壊れた文書のテストが赤
 */
class FirestoreDailyPickReaderTest {

    private fun doc(key: String, data: Map<String, Any?>) = AppResult.Ok(RawDocument(key, data))

    /** 壊れていて「無し」にした文書の（道, 理由）。 */
    private val reported = mutableListOf<Pair<String, String>>()

    private fun pickReader(reader: FakeFirestoreReader) = FirestoreDailyPickReader(reader) { path, reason -> reported += path to reason }

    @Test
    fun `鍵を指定して 1 件だけ、既定の取得元で読む`() = runBlocking {
        // iOS: DailyPickService.swift の db.collection("dailyPicks").document(dateKey).getDocument()（source は既定のまま）
        val fake = FakeFirestoreReader(documents = mapOf("dailyPicks/2026-10-26" to doc("2026-10-26", mapOf("postIds" to listOf("a", "b")))))

        val result = pickReader(fake).read("2026-10-26")

        assertEquals(AppResult.Ok(DailyPickView("2026-10-26", listOf(PostId("a"), PostId("b")))), result)
        assertEquals(listOf("dailyPicks/2026-10-26" to ReadSource.DEFAULT), fake.gets.map { it.first.path to it.second })
        assertTrue(fake.queries.isEmpty(), "rules が一覧を拒否するので、問い合わせは使わない")
    }

    @Test
    fun `文書が無ければ null`() = runBlocking {
        assertEquals(AppResult.Ok(null), pickReader(FakeFirestoreReader()).read("2026-10-26"))
        assertTrue(reported.isEmpty(), "まだ選ばれていない日は正常なので、残さない")
    }

    @Test
    fun `使える postIds が無い壊れた文書は null`() = runBlocking {
        // iOS: parse が nil → fetchDailyPick は nil（その後、前日の文書に回る）
        val fake = FakeFirestoreReader(documents = mapOf("dailyPicks/2026-10-26" to doc("2026-10-26", mapOf("postIds" to "a"))))

        assertEquals(AppResult.Ok(null), pickReader(fake).read("2026-10-26"))
    }

    @Test
    fun `壊れた文書は、道と理由を残す`() = runBlocking {
        val fake = FakeFirestoreReader(documents = mapOf("dailyPicks/2026-10-26" to doc("2026-10-26", mapOf("postIds" to "a"))))

        pickReader(fake).read("2026-10-26")

        assertEquals(listOf("dailyPicks/2026-10-26" to FirestoreDailyPickReader.REASON_NO_USABLE_POST_IDS), reported)
    }

    @Test
    fun `読めなかったときは失敗をそのまま返す`() = runBlocking {
        val fake = FakeFirestoreReader(documents = mapOf("dailyPicks/2026-10-26" to AppResult.Err(AppError.Network)))

        assertEquals(AppResult.Err(AppError.Network), pickReader(fake).read("2026-10-26"))
    }

    @Test
    fun `文書 ID に使えない鍵は読まずに null`() = runBlocking {
        // iOS: 空と「/」入りは問い合わせる前に弾く（SDK が例外で落ちるため）
        val fake = FakeFirestoreReader()
        val reader = pickReader(fake)

        assertEquals(AppResult.Ok(null), reader.read(""))
        assertEquals(AppResult.Ok(null), reader.read("2026/10-26"))
        assertTrue(fake.gets.isEmpty())
    }
}
