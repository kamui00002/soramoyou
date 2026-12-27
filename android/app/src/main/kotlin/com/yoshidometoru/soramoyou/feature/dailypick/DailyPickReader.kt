// ⭐️ 今日のおすすめの 1 日分の文書を読む（iOS: Services/DailyPickService.swift）
package com.yoshidometoru.soramoyou.feature.dailypick

import com.yoshidometoru.soramoyou.contract.AppResult
import com.yoshidometoru.soramoyou.data.model.DailyPickView
import com.yoshidometoru.soramoyou.data.remote.read.FirestoreReader
import com.yoshidometoru.soramoyou.data.remote.write.DocRef

/**
 * `dailyPicks/{dateKey}` を 1 件読む入口（画面の ViewModel の試験で偽物に替えられるよう、型にしてある）。
 */
internal fun interface DailyPickReader {

    /**
     * @return 文書が無い・使える postIds が無いときは `Ok(null)`。読めなかった（通信の断など）ときは [AppResult.Err]
     *   （呼び出し側はそこで止める。前日の文書に回さない）。
     */
    suspend fun read(dateKey: String): AppResult<DailyPickView?>
}

/**
 * [DailyPickReader] の実装。ルールは `dailyPicks` の get だけ誰でも可で、一覧と書き込みは不可（firestore.rules）。
 * だから問い合わせ（query）にせず、文書 ID を指定して 1 件だけ読む。
 *
 * 取得元は既定のまま（サーバー優先・オフラインならキャッシュ）にする。ホームの上に出す軽い枠なので、電波が悪いときに
 * 前回の文書が見えるほうが何も出ないより良い。キャッシュを強制すると古い日付のまま固まる（iOS の fetchDailyPick の注記と同じ）。
 *
 * @param reportUnreadable 壊れた文書を「無し」として扱ったときに、その道と理由を残す（本番は Logcat の警告：AppContainer）。
 */
internal class FirestoreDailyPickReader(
    private val reader: FirestoreReader,
    private val reportUnreadable: (path: String, reason: String) -> Unit,
) : DailyPickReader {

    override suspend fun read(dateKey: String): AppResult<DailyPickView?> {
        // 文書 ID に使えない鍵（空・/ を含む）は、読まずに「おすすめなし」とする（iOS も問い合わせる前に弾く）。鍵は DailyPickKey が作るので通常は来ない
        val ref = try {
            DocRef.dailyPick(dateKey)
        } catch (e: IllegalArgumentException) {
            return AppResult.Ok(null)
        }
        return when (val result = reader.get(ref)) {
            is AppResult.Err -> result
            // 文書が無い（まだ選ばれていない日）のは正常。壊れた文書（形が違う・使える postIds が 0 件）も「無し」として扱う（iOS も nil）が、
            // 画面からは「まだ選ばれていない日」と区別できないので、どの文書かをここで残す
            is AppResult.Ok -> {
                val raw = result.value ?: return AppResult.Ok(null)
                val pick = DailyPickView.from(raw)
                if (pick == null) reportUnreadable(ref.path, REASON_NO_USABLE_POST_IDS)
                AppResult.Ok(pick)
            }
        }
    }

    internal companion object {
        /** `postIds` が配列でないか、使える ID が 1 件も無い（[DailyPickView.from]）。 */
        const val REASON_NO_USABLE_POST_IDS = "noUsablePostIds"
    }
}
