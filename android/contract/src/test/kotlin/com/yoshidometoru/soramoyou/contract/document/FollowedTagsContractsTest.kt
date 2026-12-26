// ⭐️ フォロー中のタグの追加・削除の契約（USER_FOLLOWED_TAGS）と組み立ての単体テスト（Kiro android-follow 1.2・要件 6.4・6.9〜6.11・8.5・8.6）
package com.yoshidometoru.soramoyou.contract.document

import com.yoshidometoru.soramoyou.contract.Uid
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * タグのフォローは、自分の `users/{uid}` の `followedTags` への 1 件の追加（解除は 1 件の削除）と `updatedAt` だけを書く。
 * どのテストも、狙った 1 か所だけを正しい形から変え、違反が**ちょうど 1 件**であることまで見る。
 */
class FollowedTagsContractsTest {

    private val uid = Uid("USER-UID-1")
    private val now = Instant.parse("2026-12-25T01:02:03Z")
    private val userTarget = WriteTarget(documentId = uid.value, authUid = uid)

    private val follow = DocumentBuilders.followedTags(TagChange.Follow("夕焼け"), now)
    private val unfollow = DocumentBuilders.followedTags(TagChange.Unfollow("夕焼け"), now)

    private fun validateTags(doc: FsDocument): List<Violation> =
        AllowListShapeValidator.validate(ShapeContracts.USER_FOLLOWED_TAGS, doc, userTarget)

    /** 正しい形の `followedTags` の値だけを [value] に変えたときの違反。 */
    private fun shapeWithTags(value: FsValue): List<Pair<String, String>> =
        shapeOf(validateTags(follow + ("followedTags" to value)))

    @Test
    fun `契約のIDが正しい`() {
        assertEquals(ContractId.USER_FOLLOWED_TAGS, ShapeContracts.USER_FOLLOWED_TAGS.id)
    }

    @Test
    fun `タグのフォローは配列への1件の追加と更新日時だけで組み立て、契約に合格する`() {
        assertEquals(
            mapOf("followedTags" to FsValue.ArrayUnion(listOf("夕焼け")), "updatedAt" to FsValue.Time(now)),
            follow,
        )
        assertEquals(emptyList(), validateTags(follow))
    }

    @Test
    fun `タグの解除は配列からの1件の削除と更新日時だけで組み立て、契約に合格する`() {
        assertEquals(
            mapOf("followedTags" to FsValue.ArrayRemove(listOf("夕焼け")), "updatedAt" to FsValue.Time(now)),
            unfollow,
        )
        assertEquals(emptyList(), validateTags(unfollow))
    }

    @Test
    fun `タグの大文字小文字と全角半角と前後の空白は、組み立てで変わらない`() {
        listOf("Sky", "sky", "SKY", "ＳＫＹ", "ソラ", "ｿﾗ", " 空 ", "\u3000空\u3000").forEach { tag ->
            assertEquals(
                FsValue.ArrayUnion(listOf(tag)),
                DocumentBuilders.followedTags(TagChange.Follow(tag), now)["followedTags"],
                "追加: '$tag'",
            )
            assertEquals(
                FsValue.ArrayRemove(listOf(tag)),
                DocumentBuilders.followedTags(TagChange.Unfollow(tag), now)["followedTags"],
                "削除: '$tag'",
            )
        }
    }

    @Test
    fun `タグが0件の追加と削除は違反になる`() {
        assertEquals(listOf("OutOfRange" to "followedTags"), shapeWithTags(FsValue.ArrayUnion(emptyList())))
        assertEquals(listOf("OutOfRange" to "followedTags"), shapeWithTags(FsValue.ArrayRemove(emptyList())))
    }

    @Test
    fun `タグが2件の追加と削除は違反になる`() {
        assertEquals(listOf("OutOfRange" to "followedTags"), shapeWithTags(FsValue.ArrayUnion(listOf("A", "B"))))
        assertEquals(listOf("OutOfRange" to "followedTags"), shapeWithTags(FsValue.ArrayRemove(listOf("A", "B"))))
    }

    @Test
    fun `タグの一覧を値で上書きする書き方と、消す書き方は種類の違反になる`() {
        // 手元の古い一覧で、別の端末のフォローを消してしまうことを止める（1 件だけの配列でも許さない）
        listOf(FsValue.StrList(listOf("A")), FsValue.DeleteField).forEach { value ->
            assertEquals(listOf("WrongKind" to "followedTags"), shapeWithTags(value), value.toString())
        }
    }

    @Test
    fun `タグと同時に他のキーを書くと違反になる（人数の項目を含む）`() {
        listOf(
            "followersCount" to FsValue.Increment(1L),
            "followingCount" to FsValue.Increment(1L),
            "blockedUserIds" to FsValue.ArrayUnion(listOf("OTHER-UID")),
            "displayName" to FsValue.Str("name"),
        ).forEach { (key, value) ->
            assertEquals(listOf("UnexpectedKey" to key), shapeOf(validateTags(follow + (key to value))), "追加と $key")
            assertEquals(listOf("UnexpectedKey" to key), shapeOf(validateTags(unfollow + (key to value))), "削除と $key")
        }
    }

    @Test
    fun `更新日時かタグのどちらかが欠けると違反になる`() {
        listOf("followedTags", "updatedAt").forEach { key ->
            assertEquals(listOf("MissingKey" to key), shapeOf(validateTags(follow - key)), "追加で $key が無い")
            assertEquals(listOf("MissingKey" to key), shapeOf(validateTags(unfollow - key)), "削除で $key が無い")
        }
    }

    @Test
    fun `更新日時がサーバー時刻だと違反になる（端末の時刻で書く）`() {
        assertEquals(
            listOf("WrongKind" to "updatedAt"),
            shapeOf(validateTags(follow + ("updatedAt" to FsValue.ServerTime))),
        )
    }

    @Test
    fun `違反の説明にはタグの文字を入れない`() {
        val violations = validateTags(follow + ("followedTags" to FsValue.ArrayUnion(listOf("SECRET-TAG-A", "SECRET-TAG-B"))))
        val detail = (violations.single() as Violation.OutOfRange).detail
        assertTrue("SECRET" !in detail, detail)
    }
}
