// ⭐️ いいね 1 件の読み取りのモデル（組1。ギャラリーの週間・月間ランキングが数える。iOS: Models/Like.swift）
package com.yoshidometoru.soramoyou.data.model

import com.google.firebase.Timestamp
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import com.yoshidometoru.soramoyou.data.remote.write.DocRef
import java.time.Instant

/**
 * いいね 1 件（Firestore `likes/{userId}_{postId}`）。
 *
 * @property userId いいねした人。
 * @property postId いいねされた投稿。
 * @property createdAt いいねした日時。
 */
data class LikeView(val userId: Uid, val postId: PostId, val createdAt: Instant) {
    companion object {
        /**
         * `likes` の文書から作る。`userId`・`postId` が文字列でない・`createdAt` が日時でない・`postId` が投稿の道に使えない（[DocRef.isUsableId]）
         * ものは null（その 1 件だけを数えない）。いいねは他人が書いた値で、`postId` はこの後 `posts/{postId}` を読むのに使うため。
         *
         * iOS は `createdAt` が無いと読んだ時刻で埋めるが、真似ない。この問い合わせは `createdAt` の範囲で絞るので、届く文書には必ず値がある。
         */
        fun from(raw: RawDocument): LikeView? {
            val userId = raw.data["userId"] as? String ?: return null
            val postId = (raw.data["postId"] as? String)?.takeIf { DocRef.isUsableId(it) } ?: return null
            val createdAt = raw.data["createdAt"] as? Timestamp ?: return null
            return LikeView(Uid(userId), PostId(postId), Instant.ofEpochSecond(createdAt.seconds, createdAt.nanoseconds.toLong()))
        }
    }
}
