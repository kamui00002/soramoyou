// ⭐️ 投稿に付いた曲の読み取りと、音声の端末への保存の単体テスト（曲 PR 8・設計書 docs/design-music.md §4.3）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.read.StorageReadClient
import com.yoshidometoru.soramoyou.data.remote.read.StorageReadFailure
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking

/** 結果を決めて返す、Storage の読み口の偽物。読んだパスと上限を残す。 */
private class FakeStorageReadClient(var answer: () -> ByteArray) : StorageReadClient {
    val calls = mutableListOf<Pair<String, Long>>()
    override suspend fun getBytes(path: String, maxBytes: Long): ByteArray {
        calls += path to maxBytes
        return answer()
    }
}

class MusicTrackRepositoryTest {

    /** 試験ごとの音声の保存先。終わったら消す。 */
    private val root: File = createTempDirectory("music-repository").toFile()
    private val cacheDirectory = File(root, "music")

    @AfterTest
    fun deleteFiles() {
        root.deleteRecursively()
    }

    /** 公開中の曲の文書の中身（管理用スクリプトが書く形。設計書 §1.1）。 */
    private fun trackData(id: String = "sora-001", isActive: Boolean = true, bytes: Long = 4L): Map<String, Any?> = mapOf(
        "trackId" to id,
        "title" to "あさやけ",
        "mood" to "calm",
        "durationSec" to 30.0,
        "storagePath" to "music/$id.m4a",
        "bytes" to bytes,
        "order" to 0L,
        "isActive" to isActive,
    )

    private fun repository(
        documents: Map<String, AppResult<RawDocument?>> = emptyMap(),
        storage: StorageReadClient = FakeStorageReadClient { error("通信しないはず") },
        broken: MutableList<String> = mutableListOf(),
        unreadable: MutableList<Pair<String, AppError>> = mutableListOf(),
    ): Pair<DefaultMusicTrackRepository, FakeFirestoreReader> {
        val reader = FakeFirestoreReader(documents = documents)
        return DefaultMusicTrackRepository(
            reader,
            storage,
            cacheDirectory,
            Dispatchers.Unconfined,
            { path, error -> unreadable += path to error },
        ) { broken += it } to reader
    }

    private val track = MusicTrackView(trackId = "sora-001", title = "あさやけ", storagePath = "music/sora-001.m4a", bytes = 4L, isActive = true)

    // ---- 曲を引く ----

    @Test
    fun `公開中の曲は、musicTracksの1件を読んでボタンに要る項目を返す`() = runBlocking {
        val (repo, reader) = repository(mapOf("musicTracks/sora-001" to AppResult.Ok(RawDocument("sora-001", trackData()))))

        assertEquals(AppResult.Ok(track), repo.track("sora-001"))
        assertEquals(listOf("musicTracks/sora-001"), reader.gets.map { it.first.path })
    }

    @Test
    fun `取り下げ済み・下書きの曲と、無い曲は、曲なし（null）にする`() = runBlocking {
        val (repo, _) = repository(
            mapOf("musicTracks/sora-001" to AppResult.Ok(RawDocument("sora-001", trackData(isActive = false)))),
        )
        assertEquals(AppResult.Ok(null), repo.track("sora-001"))
        assertEquals(AppResult.Ok(null), repo.track("sora-404"))
    }

    @Test
    fun `読ませてもらえない・無いという失敗は曲なしにし、通信の失敗はそのまま返す`() = runBlocking {
        val (repo, _) = repository(
            mapOf(
                "musicTracks/denied" to AppResult.Err(AppError.PermissionDenied),
                "musicTracks/missing" to AppResult.Err(AppError.NotFound),
                "musicTracks/offline" to AppResult.Err(AppError.Network),
            ),
        )
        assertEquals(AppResult.Ok(null), repo.track("denied"))
        assertEquals(AppResult.Ok(null), repo.track("missing"))
        assertEquals(AppResult.Err(AppError.Network), repo.track("offline"))
    }

    @Test
    fun `読めなかった曲の文書はパスと失敗の種類を残し、無い曲は残さない`() = runBlocking {
        // 読ませてもらえない（本番の rules が古い）・通信の失敗は、曲のボタンが出ない原因を後から追えるよう残す（iOS も print で残す）。
        // 無い曲は取り下げと同じふつうの状態なので残さない（iOS も無い曲は nil で、print しない）
        val unreadable = mutableListOf<Pair<String, AppError>>()
        val (repo, _) = repository(
            mapOf(
                "musicTracks/denied" to AppResult.Err(AppError.PermissionDenied),
                "musicTracks/missing" to AppResult.Err(AppError.NotFound),
                "musicTracks/offline" to AppResult.Err(AppError.Network),
            ),
            unreadable = unreadable,
        )
        repo.track("denied")
        repo.track("missing")
        repo.track("offline")
        assertEquals(
            listOf("musicTracks/denied" to AppError.PermissionDenied, "musicTracks/offline" to AppError.Network),
            unreadable,
        )
    }

    @Test
    fun `形の違うIDは読みに行かずに曲なしにする`() = runBlocking {
        val (repo, reader) = repository()
        listOf("", "Sora_001", "../sora", "sora/001", "a".repeat(65)).forEach { id ->
            assertEquals(AppResult.Ok(null), repo.track(id), "ID: $id")
        }
        assertEquals(emptyList(), reader.gets)
    }

    @Test
    fun `壊れた曲の文書は、パスを残して曲なしにする`() = runBlocking {
        val cases = listOf(
            trackData() - "title",
            trackData() + ("bytes" to 4.0),
            trackData() + ("bytes" to 0L),
            trackData() + ("isActive" to "true"),
            trackData() - "storagePath",
            trackData() + ("trackId" to "sora-002"),
        )
        cases.forEach { data ->
            val broken = mutableListOf<String>()
            val (repo, _) = repository(mapOf("musicTracks/sora-001" to AppResult.Ok(RawDocument("sora-001", data))), broken = broken)
            assertEquals(AppResult.Ok(null), repo.track("sora-001"), "中身: $data")
            assertEquals(listOf("musicTracks/sora-001"), broken, "中身: $data")
        }
    }

    // ---- 音声を用意する ----

    @Test
    fun `音声はStorageの置き場から5MiBを上限に読み、cacheDirのmusicにIDの名前で保存する`() = runBlocking {
        val storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) }
        val (repo, _) = repository(storage = storage)

        val file = assertIs<AppResult.Ok<File>>(repo.localAudioFile(track)).value

        assertEquals(File(cacheDirectory, "sora-001.m4a"), file)
        assertContentEquals(byteArrayOf(1, 2, 3, 4), file.readBytes())
        assertEquals(listOf("music/sora-001.m4a" to 5L * 1024 * 1024), storage.calls)
        // 一時ファイルを残さない
        assertEquals(listOf("sora-001.m4a"), cacheDirectory.list()?.toList())
    }

    @Test
    fun `1字や2字の短いIDの曲も保存でき、2回目は通信しない`() = runBlocking {
        // ID の形（[a-z0-9-]{1,64}）と管理用スクリプトは 1 字の ID も通す。一時ファイルの名前の付け方で落ちないこと
        listOf("a", "ab").forEach { id ->
            val short = track.copy(trackId = id, storagePath = "music/$id.m4a")
            val storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) }
            val (repo, _) = repository(storage = storage)

            assertEquals(AppResult.Ok(File(cacheDirectory, "$id.m4a")), repo.localAudioFile(short), "ID: $id")
            assertEquals(AppResult.Ok(File(cacheDirectory, "$id.m4a")), repo.localAudioFile(short), "ID: $id")
            assertEquals(1, storage.calls.size, "ID: $id")
        }
    }

    @Test
    fun `2回目は保存した音声を使い、通信しない`() = runBlocking {
        val storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) }
        val (repo, _) = repository(storage = storage)

        repo.localAudioFile(track)
        storage.answer = { error("2 回目は通信しないはず") }
        val second = repo.localAudioFile(track)

        assertEquals(AppResult.Ok(File(cacheDirectory, "sora-001.m4a")), second)
        assertEquals(1, storage.calls.size)
    }

    @Test
    fun `取ってきた音声の大きさが違えば保存せずに大きさ違いの失敗を返し、次はまた取りに行く`() = runBlocking {
        val storage = FakeStorageReadClient { byteArrayOf(1, 2, 3) }
        val (repo, _) = repository(storage = storage)

        assertEquals(AppResult.Err(MUSIC_AUDIO_SIZE_MISMATCH), repo.localAudioFile(track))
        assertFalse(File(cacheDirectory, "sora-001.m4a").exists())

        repo.localAudioFile(track)
        assertEquals(2, storage.calls.size)
    }

    @Test
    fun `保存済みの音声の大きさが違えば捨てて取り直す`() = runBlocking {
        cacheDirectory.mkdirs()
        File(cacheDirectory, "sora-001.m4a").writeBytes(byteArrayOf(9, 9))
        val storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) }
        val (repo, _) = repository(storage = storage)

        val file = assertIs<AppResult.Ok<File>>(repo.localAudioFile(track)).value

        assertContentEquals(byteArrayOf(1, 2, 3, 4), file.readBytes())
        assertEquals(1, storage.calls.size)
    }

    @Test
    fun `Storageの失敗はその種類を返し、それ以外の例外も落とさずに失敗として返す`() = runBlocking {
        val failing = FakeStorageReadClient { throw StorageReadFailure(AppError.Network, RuntimeException("圏外")) }
        assertEquals(AppResult.Err(AppError.Network), repository(storage = failing).first.localAudioFile(track))

        val crashing = FakeStorageReadClient { throw IllegalStateException("想定外") }
        val result = repository(storage = crashing).first.localAudioFile(track)
        assertEquals(AppResult.Err(AppError.Unknown("MusicAudio.IllegalStateException")), result)
    }

    @Test
    fun `保存先がフォルダを作れない場所でも、落とさずに失敗として返す`() = runBlocking {
        // 保存先の名前の所に、ふつうのファイルを置いておく（フォルダを作れない）
        root.mkdirs()
        cacheDirectory.writeText("ふさぐ")
        val (repo, _) = repository(storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) })

        val result = repo.localAudioFile(track)

        assertTrue(result is AppResult.Err && result.error is AppError.Unknown, "結果: $result")
    }

    @Test
    fun `IDの形が違う曲は、ファイルの名前にせずに失敗として返す`() = runBlocking {
        // 確かめが抜けたら保存まで進むよう、読み口は正しい大きさの音声を返す（通信の失敗で止まって、確かめが空振りにならないように）
        val (repo, _) = repository(storage = FakeStorageReadClient { byteArrayOf(1, 2, 3, 4) })
        val result = repo.localAudioFile(track.copy(trackId = "../escape"))
        // 保存先のフォルダ（root/music）の 1 つ上に、ファイルができていない
        assertFalse(File(root, "escape.m4a").exists())
        assertEquals(AppResult.Err(AppError.Unknown("MusicAudio.invalidTrackId")), result)
    }
}
