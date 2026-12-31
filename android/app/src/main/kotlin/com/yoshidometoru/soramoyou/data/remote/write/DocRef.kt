// ⭐️ 書き込み先のドキュメントのパス。型付きの factory からしか作れない（タスク 6.2・要件 2.2）
package com.yoshidometoru.soramoyou.data.remote.write

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid

/**
 * 書き込み先のドキュメントのパス（設計書の DocRef。例 `posts/{postId}`）。
 * 文字列から自由に作れないよう、構築子を private にして型付きの factory（[user]・[post] など）だけを公開する。
 * コレクション名の綴りと ID の組み立て方は、ここにだけ書く。
 *
 * ID は 1 つの区切りでなければならない。空や `/` を含むなど Firestore の ID に使えない値（[isUsableId]）は、factory が IllegalArgumentException で止める
 * （Uid・PostId は形式を検査しない型のため。Identifiers.kt）。
 *
 * factory は次の 2 種類だけを置いた。
 * - 書き込み先の ID の形が決まっているもの（形の契約〔ContractId〕があるコレクション）：[user]・[publicProfile]・[post]・[like]
 *   （設計書の「FirestoreReader と クエリ×インデックス表」の節の、表の「単一ドキュメント」の行）。[report]（自動 ID）はタスク 29.1、
 *   [feedback]（大文字の UUID）はタスク 30 で足した
 * - 退会でサーバーから取った ID のまま消すもの（ID を組み立て直さないので、形の違う旧データも消せる。削除なので形の検査はしない）：
 *   [follow]・[draft]・[favorite]（users/{uid}/favorites）はタスク 31.2、[likeById]・[comment] はタスク 31.3 で足した
 *
 * 書き込み先でない、読むためだけの場所の [musicTrack] は、曲 PR 8 で足した（読み取りの入口 FirestoreReader も DocRef で場所を受け取るため）。
 * [dailyPick] も同じ（組1）。
 */
@JvmInline
value class DocRef private constructor(val path: String) {

    /** ドキュメント ID（パスの最後の区切り）。形の検証で「値がドキュメント ID と一致すること」を見るのに使う。 */
    val documentId: String get() = path.substringAfterLast('/')

    companion object {
        /** `users/{uid}`（非公開のユーザー文書）。 */
        fun user(uid: Uid): DocRef = DocRef("users/${segment(uid.value)}")

        /** `publicProfiles/{uid}`（公開プロフィール）。 */
        fun publicProfile(uid: Uid): DocRef = DocRef("publicProfiles/${segment(uid.value)}")

        /** `posts/{postId}`（投稿）。 */
        fun post(postId: PostId): DocRef = DocRef("posts/${segment(postId.value)}")

        /** `likes/{uid}_{postId}`（いいね。1 人が 1 投稿に 1 件だけ持てる ID の形。設計書 :709・:1039）。 */
        fun like(uid: Uid, postId: PostId): DocRef = DocRef("likes/${segment(uid.value)}_${segment(postId.value)}")

        /**
         * `feedback/{大文字の UUID}`（アプリ内フィードバック。タスク 30）。ID は書き込む側が作る大文字の UUID（iOS の `Feedback.id`：
         * Feedback.swift:44 の `UUID().uuidString`）。フィードバックは作成だけで、読み取り・更新・削除は rules が全て拒否する。
         */
        fun feedback(feedbackId: String): DocRef = DocRef("feedback/${segment(feedbackId)}")

        /**
         * `reports/{自動 ID}`（通報。タスク 29.1）。ID は書き込む側が作る Firestore の自動 ID（iOS の `addDocument` と同じ形）で、
         * 通報される投稿の ID ではない。通報は作成だけで、読み取り・更新・削除は rules が全て拒否する。
         */
        fun report(reportId: String): DocRef = DocRef("reports/${segment(reportId)}")

        /**
         * `likes/{likeId}`（いいね。タスク 31.3 の退会で消す）。[like] と違い ID を組み立て直さず、**サーバーから取った文書の ID をそのまま**渡す
         * （`postId` が欠けた・壊れた旧データのいいねも、取った文書そのものを消すため）。
         */
        fun likeById(likeId: String): DocRef = DocRef("likes/${segment(likeId)}")

        /**
         * `comments/{commentId}`（コメント。作成・削除と、タスク 31.3 の退会で使う）。作成では大文字の UUID（iOS と同じ）、
         * 消すときはサーバーから取った文書の ID をそのまま渡す。
         */
        fun comment(commentId: String): DocRef = DocRef("comments/${segment(commentId)}")

        /**
         * `follows/{followId}`（フォロー関係。タスク 31.2 の退会で消す）。ID は iOS が作る `{followerId}_{followeeId}` の形
         * （firestore.rules の follows の create）だが、退会では**サーバーから取った文書の ID をそのまま**渡す（組み立て直さない。形の違う旧データも消すため）。
         */
        fun follow(followId: String): DocRef = DocRef("follows/${segment(followId)}")

        /**
         * `follows/{followerId}_{followeeId}`（フォロー・解除・フォロワー削除で使う）。2 つの uid と、つないだ後の ID の
         * どれかが文書の ID に使えなければ止める。自分自身かどうかは見ない（作成は書き込み前の検証が止める）。
         */
        fun follow(follower: Uid, followee: Uid): DocRef =
            DocRef("follows/${segment("${segment(follower.value)}_${segment(followee.value)}")}")

        /** `drafts/{draftId}`（下書き。タスク 31.2 の退会で消す）。ID はサーバーから取った文書の ID をそのまま渡す。 */
        fun draft(draftId: String): DocRef = DocRef("drafts/${segment(draftId)}")

        /**
         * `users/{uid}/favorites/{favoriteId}`（お気に入り。保存・解除と、タスク 31.2 の退会で使う）。保存と解除では投稿の ID、退会ではサーバーから取った文書の ID
         * （iOS は投稿の ID にしている：firestore.rules の favorites の create）を、そのまま渡す。持ち主の uid と ID の両方が 1 つの区切りであること。
         */
        fun favorite(uid: Uid, favoriteId: String): DocRef =
            DocRef("users/${segment(uid.value)}/favorites/${segment(favoriteId)}")

        /**
         * `musicTracks/{trackId}`（投稿に付いた曲。曲 PR 8）。**読むためだけ**の場所で、書くのは管理用スクリプトだけ
         * （rules の musicTracks は write を全て拒否する。Android の書き込みの入口には、この場所を書く契約が無い）。
         * ID の形（[com.yoshidometoru.soramoyou.data.model.MusicTrackId]）は呼び出し側が先に確かめる。
         */
        fun musicTrack(trackId: String): DocRef = DocRef("musicTracks/${segment(trackId)}")

        /**
         * `dailyPicks/{yyyy-MM-dd}`（今日のおすすめ。組1）。**読むためだけ**の場所で、書くのはサーバーだけ
         * （rules は鍵を指定した get だけを許し、一覧と書き込みを拒否する。だから問い合わせの形〔QuerySpec〕は作らない）。
         */
        fun dailyPick(dateKey: String): DocRef = DocRef("dailyPicks/${segment(dateKey)}")

        /** ドキュメント ID の長さの上限（UTF-8 のバイト数。Firestore の決まり）。 */
        private const val MAX_ID_BYTES = 1_500

        /** Firestore が自分用に取っている ID の形（`__` で始まり `__` で終わる）。改行を挟む値も当てる。 */
        private val RESERVED_ID = Regex("__.*__", RegexOption.DOT_MATCHES_ALL)

        /**
         * Firestore のドキュメント ID に使える値か。空・`/` を含む・`.` と `..`・`__…__`・長すぎる値は使えない。
         * 文書の値から読んだ ID を、読み取りに使う前に確かめるのにも使う（使えるかの決まりは、ここにだけ書く）。
         */
        fun isUsableId(id: String): Boolean =
            id.isNotEmpty() &&
                '/' !in id &&
                id != "." &&
                id != ".." &&
                !RESERVED_ID.matches(id) &&
                id.toByteArray(Charsets.UTF_8).size <= MAX_ID_BYTES

        /** パスの 1 つの区切りとして使える ID か（[isUsableId]）を確かめて返す。 */
        private fun segment(id: String): String {
            require(isUsableId(id)) { "ドキュメント ID に使えない値" }
            return id
        }
    }
}
