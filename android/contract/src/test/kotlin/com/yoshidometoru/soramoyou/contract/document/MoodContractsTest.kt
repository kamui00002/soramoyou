// ⭐️ 気分（額縁）つきの投稿の契約と組み立ての単体テスト（気分フレーム）
package com.yoshidometoru.soramoyou.contract.document

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.StoragePath
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.model.Visibility
import com.yoshidometoru.soramoyou.contract.mood.PhotoFrame
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals

/** 気分の無い投稿の契約と文書は PostContractsTest が確かめる（期待は変えていない）。 */
class MoodContractsTest {

    private val uid = Uid("USER-UID-1")
    private val postId = PostId("EEEEEEEE-EEEE-4EEE-8EEE-EEEEEEEEEEEE")
    private val target = WriteTarget(documentId = postId.value, authUid = uid)
    private val moodKeys = setOf("mood", "frameId", "frameCaption", "frameTextColorHex", "frameFontStyle")

    private fun document(frame: PhotoFrame?): FsDocument {
        // 契約が通す、エミュレータの Storage の URL の形
        fun url(name: String) = "http://10.0.2.2:9199/v0/b/demo-soramoyou.appspot.com/o/$name?alt=media&token=abc-123"
        val image = UploadedImage(
            url("full.jpg"), url("thumb.jpg"), 1100, 950, 0,
            StoragePath("posts/USER-UID-1/public/IMG-0.jpg"), StoragePath("thumbnails/USER-UID-1/public/IMG-0_thumb.jpg"),
        )
        return DocumentBuilders.postCreate(
            NewPost(postId, uid, listOf(image), Visibility.PUBLIC, "夕焼け", emptyList(), null, null, Instant.parse("2027-01-02T01:02:03Z"), frame = frame),
        )
    }

    private fun violations(contract: ShapeContract, doc: FsDocument) =
        AllowListShapeValidator.validate(contract, doc, target).map {
            when (it) {
                is Violation.MissingKey -> "MissingKey" to it.key
                is Violation.UnexpectedKey -> "UnexpectedKey" to it.key
                is Violation.WrongKind -> "WrongKind" to it.key
                is Violation.OutOfRange -> "OutOfRange" to it.key
            }
        }

    private fun withMood(doc: FsDocument) = violations(ShapeContracts.POST_CREATE_WITH_MOOD, doc)

    @Test
    fun `15通りとも、気分と額縁とひとことを書き、契約に合格する`() {
        for (mood in Mood.entries) for (style in FrameStyle.entries) {
            val doc = document(PhotoFrame.of(mood, style, " 静かな空に\n"))
            assertEquals(
                mapOf(
                    "mood" to FsValue.Str(mood.raw),
                    "frameId" to FsValue.Str("${mood.raw}_${style.raw}"),
                    "frameCaption" to FsValue.Str("静かな空に"),
                ),
                doc.filterKeys { it in moodKeys },
            )
            assertEquals(emptyList(), withMood(doc), "$mood $style")
        }
    }

    @Test
    fun `ひとことが無ければ、そのキーだけを省く`() {
        val doc = document(PhotoFrame.of(Mood.CALM, FrameStyle.MATTE, "\u3000"))
        assertEquals(setOf("mood", "frameId"), doc.keys intersect moodKeys)
        assertEquals(emptyList(), withMood(doc))
    }

    @Test
    fun `気分が無ければどのキーも書かず、ほかの項目は気分があるときと同じ`() {
        val without = document(null)
        assertEquals(emptySet(), without.keys intersect moodKeys)
        assertEquals(without, document(PhotoFrame.of(Mood.CALM, FrameStyle.MATTE, "空")).filterKeys { it !in moodKeys })
        assertEquals(emptyList(), violations(ShapeContracts.POST_CREATE, without))
    }

    @Test
    fun `気分つきの文書は今までの契約では違反になり、気分の無い文書は気分つきの契約では違反になる`() {
        val doc = document(PhotoFrame.of(Mood.DREAMY, FrameStyle.BOTTOM_BAND, "空"))
        assertEquals(
            setOf("UnexpectedKey" to "mood", "UnexpectedKey" to "frameId", "UnexpectedKey" to "frameCaption"),
            violations(ShapeContracts.POST_CREATE, doc).toSet(),
        )
        assertEquals(setOf("MissingKey" to "mood", "MissingKey" to "frameId"), withMood(document(null)).toSet())
    }

    @Test
    fun `気分つきの契約は、決めた値だけを通す`() {
        val doc = document(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, "空"))
        val bad = listOf(
            "mood" to "Calm", "mood" to "", "mood" to "穏やか",
            "frameId" to "calm", "frameId" to "calm_bottomband", "frameId" to "classic_calm", "frameId" to "",
            "frameCaption" to "", "frameCaption" to "\u3000", "frameCaption" to "空".repeat(801),
        )
        for ((key, value) in bad) assertEquals(listOf("OutOfRange" to key), withMood(doc + (key to FsValue.Str(value))), "$key=${value.take(20)}")
        assertEquals(emptyList(), withMood(doc + ("frameCaption" to FsValue.Str("空".repeat(800)))))
        assertEquals(listOf("WrongKind" to "mood"), withMood(doc + ("mood" to FsValue.Int64(1L))))
        // 文字の色とフォントは「おまかせ」だけなので、気分つきでも書かない
        for (key in listOf("frameTextColorHex", "frameFontStyle", "editSettings", "location")) {
            assertEquals(listOf("UnexpectedKey" to key), withMood(doc + (key to FsValue.Str("x"))), key)
        }
    }

    @Test
    fun `気分つきでも、画像の入れ子の検査は今までと同じに掛かる`() {
        val doc = document(PhotoFrame.of(Mood.CALM, FrameStyle.CLASSIC, "空"))
        val image = (doc["images"] as FsValue.MapList).values.single()
        val broken = doc + ("images" to FsValue.MapList(listOf(image + ("width" to FsValue.Int64(0L)))))
        assertEquals(listOf("OutOfRange" to "images[0].width"), withMood(broken))
    }
}
