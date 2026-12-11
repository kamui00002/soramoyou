// ⭐️ 投稿に付いた曲 1 つの読み取りのモデルと、曲の ID の形（曲 PR 8・設計書 docs/design-music.md §4.2）
package com.yoshidometoru.soramoyou.data.model

/**
 * 投稿に付いた曲 1 つ（Firestore `musicTracks/{trackId}`）。書くのは管理用スクリプト（scripts/music-admin.js）だけで、アプリは読むだけ。
 * Android は聴くだけなので、iOS の `MusicTrack` のうち、ボタンに出す名前と音声を用意するのに要る項目だけを持つ
 * （気分・長さ・並び順・登録日時は、曲を選ぶ画面の無い Android では使わない）。
 *
 * @property trackId 曲の ID（ドキュメント ID と同じ。[MusicTrackId.isValid] の形）。そのまま端末のファイル名になる。
 * @property title ボタンに出す曲名。
 * @property storagePath 音声の置き場（Storage の `music/{trackId}.m4a`）。
 * @property bytes 音声ファイルの大きさ（バイト）。端末に保存した音声が壊れていないかを、これと比べて確かめる。
 * @property isActive true＝公開中。false は「まだ公開していない下書き」と「取り下げた曲」の両方。
 */
data class MusicTrackView(
    val trackId: String,
    val title: String,
    val storagePath: String,
    val bytes: Long,
    val isActive: Boolean,
) {
    companion object {
        /**
         * `musicTracks` の文書の中身から作る。必須の項目が欠ける・型が違う・ID の形が違う・中の `trackId` がドキュメント ID と
         * ずれている・大きさが 1 バイト未満、のどれかなら null（呼び出し側が壊れた文書として記録して飛ばす）。
         * 整数は SDK が Long で返すので、`bytes` は Long だけを読む（PostDocumentReader の画像の大きさと同じ）。
         *
         * @param id ドキュメント ID。
         * @param data ドキュメントの中身。
         */
        fun from(id: String, data: Map<String, Any?>): MusicTrackView? {
            // ID はそのまま端末のファイル名になるので、形の違う ID の曲は作らせない（`../` などが紛れ込む余地を無くす。iOS と同じ）
            if (!MusicTrackId.isValid(id) || data["trackId"] != id) return null
            val title = data["title"] as? String ?: return null
            val storagePath = data["storagePath"] as? String ?: return null
            val bytes = (data["bytes"] as? Long)?.takeIf { it > 0 } ?: return null
            val isActive = data["isActive"] as? Boolean ?: return null
            return MusicTrackView(trackId = id, title = title, storagePath = storagePath, bytes = bytes, isActive = isActive)
        }
    }
}

/** 曲の ID の形（rules の `isValidMusicTrackId`・iOS の `MusicTrack.isValidID`・scripts/music-admin.js と同じ式）。 */
object MusicTrackId {

    /** 小文字の英数字とハイフンだけの 1〜64 字。 */
    private val PATTERN = Regex("[a-z0-9-]{1,64}")

    /** [raw] の全体が曲の ID の形か（一部だけ合う値や、末尾に改行が付いた値は通さない。iOS の `wholeMatch` と同じ）。 */
    fun isValid(raw: String): Boolean = PATTERN.matches(raw)
}
