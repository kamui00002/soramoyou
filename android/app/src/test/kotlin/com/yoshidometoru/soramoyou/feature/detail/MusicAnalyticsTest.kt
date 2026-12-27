// ⭐️ 投稿の曲の計装（music_played・music_play_failed）の項目を、iOS と同じ名前で、窓口の浄化を通しても落とさずに送ることの単体テスト（曲 PR 8・設計書 docs/design-music.md §6）
package com.yoshidometoru.soramoyou.feature.detail

import com.yoshidometoru.soramoyou.data.model.MusicTrackView
import com.yoshidometoru.soramoyou.platform.DefaultAnalyticsFacade
import com.yoshidometoru.soramoyou.platform.EventName
import com.yoshidometoru.soramoyou.platform.FakeCrashReporter
import com.yoshidometoru.soramoyou.platform.FirebaseAnalyticsClient
import com.yoshidometoru.soramoyou.platform.PostHogClient
import com.yoshidometoru.soramoyou.ui.UiTextSources
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * ViewModel の試験の記録係は、窓口の浄化（AnalyticsSanitizer：`auth` などを含むキーを伏せ、文字列のメールなどを置き換える）を通らない。
 * ここでは本物の窓口（DefaultAnalyticsFacade）に通し、曲の項目が伏せられず、そのまま PostHog と Firebase Analytics に届くことを確かめる。
 */
class MusicAnalyticsTest {

    private class CapturingPostHog : PostHogClient {
        val captured = mutableListOf<Pair<String, Map<String, Any>>>()
        override fun capture(event: String, properties: Map<String, Any>) {
            captured += event to properties
        }
        override fun screen(title: String) = Unit
        override fun identify(distinctId: String) = Unit
        override fun reset() = Unit
    }

    private class CapturingFirebase : FirebaseAnalyticsClient {
        val logged = mutableListOf<Pair<String, Map<String, Any>>>()
        override fun logEvent(name: String, params: Map<String, Any>) {
            logged += name to params
        }
        override fun setUserId(id: String?) = Unit
    }

    private val track = MusicTrackView(trackId = "sora-001", title = "あさやけ", storagePath = "music/sora-001.m4a", bytes = 4L, isActive = true)

    @Test
    fun `music_playedとmusic_play_failedの項目は、窓口を通しても伏せられずに両方へ届く`() {
        val postHog = CapturingPostHog()
        val firebase = CapturingFirebase()
        val facade = DefaultAnalyticsFacade(postHog, firebase, FakeCrashReporter())

        facade.logEvent(EventName.MUSIC_PLAYED, musicPlayedParams(track, isOwnPost = true))
        facade.logEvent(EventName.MUSIC_PLAY_FAILED, musicPlayFailedParams(track, MUSIC_FAILURE_SIZE_MISMATCH))

        assertEquals(
            listOf(
                "music_played" to mapOf<String, Any>("track_id" to "sora-001", "track_title" to "あさやけ", "is_own_post" to true),
                "music_play_failed" to mapOf<String, Any>("track_id" to "sora-001", "reason" to "size_mismatch"),
            ),
            postHog.captured,
        )
        // Firebase Analytics は真偽値を持てないので、窓口が 1／0 にする（既存の投稿完了のイベントと同じ扱い）
        assertEquals(
            listOf(
                "music_played" to mapOf<String, Any>("track_id" to "sora-001", "track_title" to "あさやけ", "is_own_post" to 1L),
                "music_play_failed" to mapOf<String, Any>("track_id" to "sora-001", "reason" to "size_mismatch"),
            ),
            firebase.logged,
        )
    }

    @Test
    fun `失敗の理由の3つの値と項目の名前は、iOSが送るものと同じ`() {
        assertEquals(listOf("network", "size_mismatch", "playback"), listOf(MUSIC_FAILURE_NETWORK, MUSIC_FAILURE_SIZE_MISMATCH, MUSIC_FAILURE_PLAYBACK))
        val player = UiTextSources.iosSource("Services/MusicPlayer.swift")
        listOf(MUSIC_FAILURE_NETWORK, MUSIC_FAILURE_SIZE_MISMATCH, MUSIC_FAILURE_PLAYBACK).forEach { reason ->
            assertTrue("\"$reason\"" in player, "iOS の MusicPlayer.swift に理由「$reason」が無い")
        }
        assertTrue("[\"track_id\": track.id, \"reason\": reason]" in player, "iOS の music_play_failed の項目が変わった")

        val button = UiTextSources.iosSource("Views/Components/PostMusicButton.swift")
        listOf("\"track_id\": track.id", "\"track_title\": track.title", "\"is_own_post\": isOwnPost").forEach { entry ->
            assertTrue(entry in button, "iOS の music_played の項目に「$entry」が無い")
        }
        assertEquals(setOf("track_id", "track_title", "is_own_post"), musicPlayedParams(track, isOwnPost = false).keys)
        assertEquals(setOf("track_id", "reason"), musicPlayFailedParams(track, MUSIC_FAILURE_NETWORK).keys)
    }
}
