// ⭐️ フォロー文書の作成の契約（FOLLOW_CREATE）と組み立ての単体テスト（Kiro android-follow 1.1・要件 1.5・8.3・8.4・8.6）
package com.yoshidometoru.soramoyou.contract.document

import com.yoshidometoru.soramoyou.contract.Uid
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * フォロー文書は「フォローした人の uid・相手の uid・作成日時」の 3 項目だけで、ドキュメント ID は `{自分の uid}_{相手の uid}`
 * （firestore.rules の follows の create）。rules は自分自身へのフォローと余計な項目を止めないので、契約で止める。
 *
 * どのテストも、狙った 1 か所だけを正しい形から変え、違反が**ちょうど 1 件**であることまで見る（ほかの理由で偶然違反になるのを避ける）。
 */
class FollowContractsTest {

    private val me = Uid("USER-UID-1")
    private val other = Uid("USER-UID-2")
    private val now = Instant.parse("2026-12-25T01:02:03Z")

    /** フォロー文書の書き込み先。ドキュメント ID は `{自分の uid}_{相手の uid}`。 */
    private val followTarget = WriteTarget(documentId = "${me.value}_${other.value}", authUid = me)

    private fun validateFollow(doc: FsDocument, target: WriteTarget = followTarget): List<Violation> =
        AllowListShapeValidator.validate(ShapeContracts.FOLLOW_CREATE, doc, target)

    private val validFollow: FsDocument = mapOf(
        "followerId" to FsValue.Str(me.value),
        "followeeId" to FsValue.Str(other.value),
        "createdAt" to FsValue.Time(now),
    )

    @Test
    fun `契約のIDが正しい`() {
        assertEquals(ContractId.FOLLOW_CREATE, ShapeContracts.FOLLOW_CREATE.id)
    }

    @Test
    fun `組み立てたフォロー文書は3項目だけで、契約に合格する`() {
        val doc = DocumentBuilders.followCreate(me, other, now)
        assertEquals(validFollow, doc)
        assertEquals(emptyList(), validateFollow(doc))
    }

    @Test
    fun `フォローした人が自分でないと違反になる`() {
        assertEquals(
            listOf("OutOfRange" to "followerId"),
            shapeOf(validateFollow(validFollow + ("followerId" to FsValue.Str("THIRD-UID")))),
        )
    }

    @Test
    fun `相手が空だと、ドキュメントIDが uid_ でも違反になる`() {
        assertEquals(
            listOf("OutOfRange" to "followeeId"),
            shapeOf(
                validateFollow(
                    validFollow + ("followeeId" to FsValue.Str("")),
                    WriteTarget(documentId = "${me.value}_", authUid = me),
                ),
            ),
        )
    }

    @Test
    fun `自分自身へのフォローは、ドキュメントIDが uid_uid で合っていても違反になる`() {
        val doc = DocumentBuilders.followCreate(me, me, now)
        val selfTarget = WriteTarget(documentId = "${me.value}_${me.value}", authUid = me)

        // 前提：いいねと同じ制約なら通る形であること。通らない形だと、制約を戻す陽性対照が赤にならない
        assertNull(ValueConstraint.DocumentIdIsAuthUidAndValue.check(FsValue.Str(me.value), selfTarget, doc))

        assertEquals(listOf("OutOfRange" to "followeeId"), shapeOf(validateFollow(doc, selfTarget)))
    }

    @Test
    fun `ドキュメントIDが 自分のuid_相手のuid と食い違うと違反になる`() {
        // 相手の値だけを変える（ドキュメント ID は元の相手のまま）
        assertEquals(
            listOf("OutOfRange" to "followeeId"),
            shapeOf(validateFollow(validFollow + ("followeeId" to FsValue.Str("THIRD-UID")))),
        )
        // ドキュメント ID の向きが逆（相手が自分をフォローしている文書の場所）
        assertEquals(
            listOf("OutOfRange" to "followeeId"),
            shapeOf(validateFollow(validFollow, WriteTarget(documentId = "${other.value}_${me.value}", authUid = me))),
        )
    }

    @Test
    fun `4項目目のキーを持つフォロー文書は違反になる`() {
        assertEquals(
            listOf("UnexpectedKey" to "updatedAt"),
            shapeOf(validateFollow(validFollow + ("updatedAt" to FsValue.Time(now)))),
        )
    }

    @Test
    fun `フォロワー数とフォロー中の数を書くと違反になる`() {
        listOf("followersCount", "followingCount").forEach { key ->
            assertEquals(
                listOf("UnexpectedKey" to key),
                shapeOf(validateFollow(validFollow + (key to FsValue.Increment(1L)))),
                key,
            )
        }
    }

    @Test
    fun `3項目のどれかが欠けると違反になる`() {
        listOf("followerId", "followeeId", "createdAt").forEach { key ->
            assertEquals(listOf("MissingKey" to key), shapeOf(validateFollow(validFollow - key)), key)
        }
    }

    @Test
    fun `作成日時がサーバー時刻だと違反になる（端末の時刻で書く）`() {
        assertEquals(
            listOf("WrongKind" to "createdAt"),
            shapeOf(validateFollow(validFollow + ("createdAt" to FsValue.ServerTime))),
        )
    }
}
