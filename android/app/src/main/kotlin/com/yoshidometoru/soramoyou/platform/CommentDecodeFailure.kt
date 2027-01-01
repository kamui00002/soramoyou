// ⭐️ 読み込んだコメントを 1 件変換できず飛ばしたことの記録（組4）
package com.yoshidometoru.soramoyou.platform

/** `userId`・`postId`・`content` のどれかが無いか文字列でない（iOS の `CommentModelError.missingRequiredFields` と同じ名前）。 */
const val COMMENT_DECODE_REASON_MISSING_REQUIRED_FIELDS: String = "missingRequiredFields"

/**
 * 読み込んだコメントを 1 件変換できず飛ばしたことを、分析イベント `comment_decode_failed` として送る。
 * 項目は iOS（FirestoreDocumentDecoder.swift の `report`）と同じ `path`・`error`。
 * Crashlytics には送らない（理由は [logPostDecodeFailed] と同じ）。
 *
 * @param path 飛ばしたドキュメントのパス（例：`comments/abc123`）
 * @param reason 飛ばした理由（[COMMENT_DECODE_REASON_MISSING_REQUIRED_FIELDS]）
 */
fun AnalyticsFacade.logCommentDecodeFailed(path: String, reason: String) {
    logEvent(
        EventName.COMMENT_DECODE_FAILED,
        mapOf(
            "path" to ParamValue.S(path),
            "error" to ParamValue.S(reason),
        ),
    )
}
