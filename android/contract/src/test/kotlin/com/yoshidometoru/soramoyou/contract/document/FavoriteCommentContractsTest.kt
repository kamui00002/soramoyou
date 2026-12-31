// ⭐️ お気に入りとコメントの書き込みの契約（FAVORITE_CREATE・COMMENT_CREATE・POST_COMMENT_DELTA）と組み立ての単体テスト（組4 の土台）
package com.yoshidometoru.soramoyou.contract.document

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.cps
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * どのテストも、狙った 1 か所だけを正しい形から変え、違反が**ちょうど 1 件**であることまで見る（ほかの理由で偶然違反になるのを避ける）。
 * 退会用の「-1 だけ」の契約（POST_COMMENT_COUNTER）は CommentCounterContractTest が見る。
 */
class FavoriteCommentContractsTest {

    private val me = Uid("USER-UID-1")
    private val postId = PostId("POST-ID-1")
    private val now = Instant.parse("2026-12-27T01:02:03Z")

    @Test
    fun `契約のIDは操作ごとに正しい`() {
        assertEquals(ContractId.FAVORITE_CREATE, ShapeContracts.FAVORITE_CREATE.id)
        assertEquals(ContractId.COMMENT_CREATE, ShapeContracts.COMMENT_CREATE.id)
        assertEquals(ContractId.POST_COMMENT_DELTA, ShapeContracts.POST_COMMENT_DELTA.id)
    }

    // ---- お気に入り（FAVORITE_CREATE） ----

    private val validFavorite: FsDocument = mapOf(
        "postId" to FsValue.Str(postId.value),
        "createdAt" to FsValue.Time(now),
    )

    private fun validateFavorite(doc: FsDocument, documentId: String = postId.value): List<Violation> =
        AllowListShapeValidator.validate(ShapeContracts.FAVORITE_CREATE, doc, WriteTarget(documentId, me))

    @Test
    fun `組み立てたお気に入りは2項目だけで、契約に合格する`() {
        val doc = DocumentBuilders.favoriteCreate(postId, now)
        assertEquals(validFavorite, doc)
        assertEquals(emptyList(), validateFavorite(doc))
    }

    @Test
    fun `お気に入りの余分な項目・欠けた項目・文書IDと違う投稿ID・サーバー時刻は違反になる`() {
        assertEquals(
            listOf("UnexpectedKey" to "userId"),
            shapeOf(validateFavorite(validFavorite + ("userId" to FsValue.Str(me.value)))),
        )
        validFavorite.keys.forEach { key ->
            assertEquals(listOf("MissingKey" to key), shapeOf(validateFavorite(validFavorite - key)), key)
        }
        assertEquals(listOf("OutOfRange" to "postId"), shapeOf(validateFavorite(validFavorite, documentId = "POST-ID-2")))
        assertEquals(
            listOf("WrongKind" to "createdAt"),
            shapeOf(validateFavorite(validFavorite + ("createdAt" to FsValue.ServerTime))),
        )
    }

    // ---- コメント（COMMENT_CREATE） ----

    private val minimalComment: FsDocument = mapOf(
        "userId" to FsValue.Str(me.value),
        "postId" to FsValue.Str(postId.value),
        "content" to FsValue.Str("きれいな空"),
        "createdAt" to FsValue.Time(now),
    )

    private fun validateComment(doc: FsDocument): List<Violation> =
        AllowListShapeValidator.validate(ShapeContracts.COMMENT_CREATE, doc, WriteTarget("COMMENT-ID-1", me))

    private fun withContent(content: String): FsDocument = minimalComment + ("content" to FsValue.Str(content))

    @Test
    fun `名前もアイコンも無いコメントは、キーごと省いて4項目で組み立て、契約に合格する`() {
        val doc = DocumentBuilders.commentCreate(NewComment(me, postId, "きれいな空", now, authorName = null, authorPhotoUrl = null))
        assertEquals(minimalComment, doc)
        assertEquals(emptyList(), validateComment(doc))
    }

    @Test
    fun `名前だけのコメントは5項目で組み立て、契約に合格する`() {
        val doc = DocumentBuilders.commentCreate(NewComment(me, postId, "きれいな空", now, authorName = "そら", authorPhotoUrl = null))
        assertEquals(minimalComment + ("authorName" to FsValue.Str("そら")), doc)
        assertEquals(emptyList(), validateComment(doc))
    }

    @Test
    fun `アイコンのURLはiOSの綴りのキーでそのまま出し、形が違えば契約が止める`() {
        // ⚠️ 正しい形の URL が契約に合格することは、ここでは確かめていない（組4 の土台の報告に書いた）
        listOf("https://example.com/me.jpg", "").forEach { url ->
            val doc = DocumentBuilders.commentCreate(NewComment(me, postId, "きれいな空", now, authorName = null, authorPhotoUrl = url))
            assertEquals(minimalComment + ("authorPhotoURL" to FsValue.Str(url)), doc)
            assertEquals(listOf("OutOfRange" to "authorPhotoURL"), shapeOf(validateComment(doc)), url)
        }
    }

    @Test
    fun `コメントの余分な項目・欠けた項目・他人のuid・空の投稿ID・空白だけの名前・サーバー時刻は違反になる`() {
        assertEquals(
            listOf("UnexpectedKey" to "updatedAt"),
            shapeOf(validateComment(minimalComment + ("updatedAt" to FsValue.Time(now)))),
        )
        minimalComment.keys.forEach { key ->
            assertEquals(listOf("MissingKey" to key), shapeOf(validateComment(minimalComment - key)), key)
        }
        assertEquals(
            listOf("OutOfRange" to "userId"),
            shapeOf(validateComment(minimalComment + ("userId" to FsValue.Str("OTHER-UID")))),
        )
        assertEquals(
            listOf("OutOfRange" to "postId"),
            shapeOf(validateComment(minimalComment + ("postId" to FsValue.Str("")))),
        )
        assertEquals(
            listOf("OutOfRange" to "authorName"),
            shapeOf(validateComment(minimalComment + ("authorName" to FsValue.Str(cps(0x3000))))),
        )
        assertEquals(
            listOf("WrongKind" to "createdAt"),
            shapeOf(validateComment(minimalComment + ("createdAt" to FsValue.ServerTime))),
        )
    }

    @Test
    fun `コメントの本文は、空と空白だけ（全角空白を含む）が違反になる`() {
        listOf("", cps(0x20, 0x0A), cps(0x3000, 0x3000)).forEach { blank ->
            assertEquals(listOf("OutOfRange" to "content"), shapeOf(validateComment(withContent(blank))), "長さ ${blank.length}")
        }
    }

    @Test
    fun `コメントの本文は、UTF16の長さで500まで通り、501で違反になる`() {
        assertEquals(emptyList(), validateComment(withContent("a".repeat(500))))
        assertEquals(listOf("OutOfRange" to "content"), shapeOf(validateComment(withContent("a".repeat(501)))))

        // 絵文字は 1 つで 2。250 個でちょうど 500、もう 1 文字で 501（書記素で数えると 251 なので、数え方の取り違えに気づける）
        val sunBehindCloud = cps(0x1F324)
        assertEquals(2, sunBehindCloud.length)
        assertEquals(emptyList(), validateComment(withContent(sunBehindCloud.repeat(250))))
        assertEquals(
            listOf("OutOfRange" to "content"),
            shapeOf(validateComment(withContent(sunBehindCloud.repeat(250) + "a"))),
        )
    }

    // ---- コメント数の増減（POST_COMMENT_DELTA） ----

    private fun validateDelta(doc: FsDocument): List<Violation> =
        AllowListShapeValidator.validate(ShapeContracts.POST_COMMENT_DELTA, doc, WriteTarget(postId.value, me))

    @Test
    fun `コメント数の増減は、プラス1とマイナス1だけが通り、0とプラスマイナス2は違反になる`() {
        listOf(1, -1).forEach { assertEquals(emptyList(), validateDelta(DocumentBuilders.commentCounter(it)), "$it") }
        listOf(0, 2, -2).forEach { delta ->
            assertEquals(
                listOf("OutOfRange" to "commentsCount"),
                shapeOf(validateDelta(DocumentBuilders.commentCounter(delta))),
                "$delta",
            )
        }
    }

    @Test
    fun `コメント数の増減に、更新日時・いいね数を混ぜる形と、値で上書きする形は違反になる`() {
        val plusOne = DocumentBuilders.commentCounter(1)
        assertEquals(
            listOf("UnexpectedKey" to "updatedAt"),
            shapeOf(validateDelta(plusOne + ("updatedAt" to FsValue.Time(now)))),
        )
        assertEquals(
            listOf("UnexpectedKey" to "likesCount"),
            shapeOf(validateDelta(plusOne + DocumentBuilders.likeCounter(1))),
        )
        assertEquals(
            listOf("WrongKind" to "commentsCount"),
            shapeOf(validateDelta(mapOf("commentsCount" to FsValue.Int64(1L)))),
        )
        assertEquals(listOf("MissingKey" to "commentsCount"), shapeOf(validateDelta(emptyMap())))
    }
}
