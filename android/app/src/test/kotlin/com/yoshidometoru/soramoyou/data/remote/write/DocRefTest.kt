// ⭐️ 書き込み先のパスの factory の単体テスト（タスク 6.2）
package com.yoshidometoru.soramoyou.data.remote.write

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** コレクション名の綴りと ID の組み立て方が、設計書の表（design.md:709）のとおりであることを確かめる。 */
class DocRefTest {

    @Test
    fun `factoryは設計書のパスの形を作る`() {
        assertEquals("users/U1", DocRef.user(Uid("U1")).path)
        assertEquals("publicProfiles/U1", DocRef.publicProfile(Uid("U1")).path)
        assertEquals("posts/P1", DocRef.post(PostId("P1")).path)
        assertEquals("likes/U1_P1", DocRef.like(Uid("U1"), PostId("P1")).path)
        assertEquals("reports/R1", DocRef.report("R1").path)
        assertEquals("feedback/BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB", DocRef.feedback("BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB").path)
        // 曲 PR 8：読むためだけの場所（設計書 docs/design-music.md §1.1）
        assertEquals("musicTracks/sora-001", DocRef.musicTrack("sora-001").path)
    }

    @Test
    fun `documentIdはパスの最後の区切り`() {
        assertEquals("P1", DocRef.post(PostId("P1")).documentId)
        assertEquals("U1_P1", DocRef.like(Uid("U1"), PostId("P1")).documentId)
        assertEquals("R1", DocRef.report("R1").documentId)
        assertEquals("F1", DocRef.feedback("F1").documentId)
    }

    @Test
    fun `空のIDや、スラッシュを含むIDでは作れない`() {
        assertFailsWith<IllegalArgumentException> { DocRef.user(Uid("a/b/c")) }
        assertFailsWith<IllegalArgumentException> { DocRef.publicProfile(Uid("")) }
        assertFailsWith<IllegalArgumentException> { DocRef.post(PostId("")) }
        assertFailsWith<IllegalArgumentException> { DocRef.like(Uid("U1"), PostId("P1/x")) }
        assertFailsWith<IllegalArgumentException> { DocRef.report("") }
        assertFailsWith<IllegalArgumentException> { DocRef.report("R1/x") }
        assertFailsWith<IllegalArgumentException> { DocRef.feedback("") }
        assertFailsWith<IllegalArgumentException> { DocRef.feedback("F1/x") }
        assertFailsWith<IllegalArgumentException> { DocRef.musicTrack("") }
        assertFailsWith<IllegalArgumentException> { DocRef.musicTrack("../x") }
    }

    @Test
    fun `フォロー文書の場所は、フォローする人、フォローされる人の順にuidをつないで作る`() {
        assertEquals("follows/A1_B2", DocRef.follow(Uid("A1"), Uid("B2")).path)
        assertEquals("follows/B2_A1", DocRef.follow(Uid("B2"), Uid("A1")).path)
        assertEquals("A1_B2", DocRef.follow(Uid("A1"), Uid("B2")).documentId)
    }

    @Test
    fun `フォロー文書の場所は、どちらかのuidが文書IDに使えなければ作れない`() {
        for (bad in listOf("", "a/b", ".", "..", "__x__")) {
            assertFailsWith<IllegalArgumentException>("フォローする人=$bad") { DocRef.follow(Uid(bad), Uid("B2")) }
            assertFailsWith<IllegalArgumentException>("フォローされる人=$bad") { DocRef.follow(Uid("A1"), Uid(bad)) }
        }
    }

    @Test
    fun `フォロー文書の場所は、つないだ後のIDが使えなければ作れない`() {
        // 片方ずつは使えるが、つなぐと Firestore が予約している形（__ で始まり __ で終わる）になる
        assertFailsWith<IllegalArgumentException> { DocRef.follow(Uid("__a"), Uid("b__")) }
        // 片方ずつは長さの上限（1500 バイト）の内側だが、つなぐと超える
        assertFailsWith<IllegalArgumentException> { DocRef.follow(Uid("a".repeat(800)), Uid("b".repeat(800))) }
    }
}
