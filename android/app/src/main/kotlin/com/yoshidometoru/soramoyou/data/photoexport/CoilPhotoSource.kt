// ☁️ 画面と同じ画像の読み込み（Coil）から、写真の元のバイト列を取り出す（android-photo-save-share）
package com.yoshidometoru.soramoyou.data.photoexport

import android.content.Context
import coil3.SingletonImageLoader
import coil3.request.CachePolicy
import coil3.request.ErrorResult
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 写真の元のバイト列を読む口。読めなければ null か例外。 */
fun interface PhotoSource {
    suspend fun read(url: String): ByteArray?
}

/**
 * [PhotoSource] の本番の実装。画面の画像と同じ ImageLoader で読み、ディスクのキャッシュに入った元のファイルを写す。
 * 画面に出ている写真なら、たいてい通信せずに済む。キャッシュはログアウトのときに消える（CoilImageCacheCleaner）。
 */
class CoilPhotoSource(private val context: Context) : PhotoSource {
    override suspend fun read(url: String): ByteArray? {
        val loader = SingletonImageLoader.get(context)
        val request = ImageRequest.Builder(context)
            .data(url)
            // 絵そのものは使わないので、いちばん小さく描かせる（キャッシュに入るのは元のファイル）
            .size(1)
            // メモリから返ると、ディスクのキャッシュの場所が分からないことがある
            .memoryCachePolicy(CachePolicy.DISABLED)
            .build()
        return when (val result = loader.execute(request)) {
            // メモリ不足などの Error は、画面を落とさない失敗に替える（型の名前だけを残す）
            is ErrorResult -> throw (result.throwable as? Exception ?: IllegalStateException(result.throwable.javaClass.simpleName))
            is SuccessResult -> withContext(Dispatchers.IO) {
                result.diskCacheKey?.let { key ->
                    loader.diskCache?.openSnapshot(key)?.use { it.data.toFile().readBytes() }
                }
            }
        }
    }
}
