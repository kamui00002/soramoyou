// ⭐️ 投稿 1 件に付ける額縁：気分・形・ひとこと（気分フレーム）
package com.yoshidometoru.soramoyou.contract.mood

import com.yoshidometoru.soramoyou.contract.model.FrameStyle
import com.yoshidometoru.soramoyou.contract.model.Mood
import com.yoshidometoru.soramoyou.contract.rules.TextLimits

/**
 * 投稿 1 件に付ける額縁。写真に焼き込む絵も、文書の `mood`・`frameId`・`frameCaption` も、この 1 つの値から作る
 * （別々に持つと、焼いた額縁と文書の値が食い違いうるため）。
 *
 * @property caption 額縁に書くひとこと（投稿のキャプションとは別）。1 行にし、前後の空白を取り除いた後の値で、空なら `null`。
 *   入力欄の値からは [of] で作る。ここに空白だけの文字列が残ると「字の無い帯」が焼かれるので、作った時点で確かめる。
 *   長さはここでは見ない（[TextLimits.isFrameCaptionWithinLimit] と契約が見る）。
 */
data class PhotoFrame(val mood: Mood, val style: FrameStyle, val caption: String?) {
    init {
        require(caption == normalizedCaption(caption.orEmpty())) { "ひとことは of で整えてから渡す" }
    }

    /** 文書の `frameId`。iOS と同じ `{気分}_{形}`。 */
    val frameId: String get() = "${mood.raw}_${style.raw}"

    companion object {
        /** 入力欄の値 [rawCaption] を整えて額縁を作る。 */
        fun of(mood: Mood, style: FrameStyle, rawCaption: String): PhotoFrame = PhotoFrame(mood, style, normalizedCaption(rawCaption))

        /** 改行（CRLF は 1 つ）を半角の空白 1 つにして、1 行にする。ひとことの入力欄も、貼り付けた文にこれを使う。 */
        fun singleLine(text: String): String = text.replace(LINE_BREAKS, " ")

        /** 1 行にして前後の空白（全角・ゼロ幅を含む）を取り除く。空になったら `null`。文字数の判定もこの値で行う。 */
        fun normalizedCaption(raw: String): String? = TextLimits.trimWhitespace(singleLine(raw)).ifEmpty { null }

        private val LINE_BREAKS = Regex("\\r\\n|[\\n\\u000B\\u000C\\r\\u0085\\u2028\\u2029]")
    }
}
