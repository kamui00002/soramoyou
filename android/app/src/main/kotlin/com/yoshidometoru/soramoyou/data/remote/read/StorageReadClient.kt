// ☁️ Storage からバイト列を読む継ぎ目と、本番の実装（曲 PR 8・設計書 docs/design-music.md §4.2）
package com.yoshidometoru.soramoyou.data.remote.read

import com.google.firebase.storage.FirebaseStorage
import com.google.firebase.storage.StorageException
import com.yoshidometoru.soramoyou.contract.AppError
import com.yoshidometoru.soramoyou.data.remote.write.storageErrorOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.tasks.await

/**
 * Storage のオブジェクトを、端末のメモリにバイト列として読む（投稿に付いた曲の音声。ダウンロード URL は使わない：設計書 §7）。
 * 読むだけで、書き込み・削除は持たない（書き込みは write パッケージの StorageGateway だけ）。試験では偽物に差し替える。
 */
internal interface StorageReadClient {

    /**
     * [path] のオブジェクトを読む。[maxBytes] より大きければ失敗にする（大きすぎるものをメモリに載せない）。
     *
     * @throws StorageReadFailure 読めなかったとき（通信・権限・無い・大きすぎる、など）。取り消しの例外だけは、そのまま伝える。
     */
    suspend fun getBytes(path: String, maxBytes: Long): ByteArray
}

/**
 * Storage から読めなかった理由。
 *
 * @property error 失敗の種類（Storage の失敗の写し方は書き込みの側と同じ [storageErrorOf]）。
 */
internal class StorageReadFailure(val error: AppError, cause: Throwable) : Exception(cause)

/**
 * [StorageReadClient] の本番の実装。
 *
 * @param storage Storage のインスタンスを得る（AppContainer の `storage`）。インスタンスを得るのは AppContainer だけにするため
 *   （FirebaseInstanceCreationSiteTest）、ここでは受け取ったものを使う。エミュレータへの向け替えと再試行の上限（約 1 分）も、
 *   AppContainer が済ませている。
 */
internal class FirebaseStorageReadClient(private val storage: () -> FirebaseStorage) : StorageReadClient {

    override suspend fun getBytes(path: String, maxBytes: Long): ByteArray =
        try {
            storage().getReference(path).getBytes(maxBytes).await()
        } catch (e: CancellationException) {
            // 画面を離れて読むのをやめた。失敗として扱わない
            throw e
        } catch (e: StorageException) {
            throw StorageReadFailure(storageErrorOf(e.errorCode), e)
        } catch (e: Exception) {
            // 大きすぎる（上限を超えた）ときなど、StorageException でない形で失敗することがあるので、種類だけ載せて失敗にする
            throw StorageReadFailure(AppError.Unknown("StorageRead(${e.javaClass.simpleName})"), e)
        }
}
