// ⭐️ フォロー中のタグが無い人のために、自分の投稿からよく使うタグを選ぶ（android-for-you 要件 3.9・3.10）
package com.yoshidometoru.soramoyou.data.repository

import com.yoshidometoru.soramoyou.data.remote.RawDocument

/** 補いのタグの数の上限（iOS と同じ 10 個）。 */
internal const val MAX_INFERRED_TAGS: Int = 10

/**
 * 自分の投稿の文書 [ownPosts] から、使った投稿の数が多い順にタグを [limit] 個まで選ぶ。同じ数なら名前の昇順。
 *
 * - 画面用の投稿（PostView）に変えずに数える。変えると、写真を表示できない投稿が飛び、iPhone と違うタグになる
 * - 1 つの投稿の中の同じタグは 1 回と数える。空白だけのタグは除く。タグの文字は変えない
 * - 文字列でない要素が混じる投稿は、タグなしとして数える（iOS の読み方と同じ）
 */
internal fun rankForYouTags(ownPosts: List<RawDocument>, limit: Int = MAX_INFERRED_TAGS): List<String> {
    if (limit <= 0) return emptyList()
    return ownPosts
        .flatMap { hashtagsOf(it).toSet() }
        .filter { it.isNotBlank() }
        .groupingBy { it }
        .eachCount()
        .entries
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
        .take(limit)
        .map { it.key }
}

/** 投稿の文書の `hashtags`。配列でないか、文字列でない要素が混じれば空。 */
private fun hashtagsOf(document: RawDocument): List<String> {
    val values = document.data["hashtags"] as? List<*> ?: return emptyList()
    val tags = values.filterIsInstance<String>()
    return if (tags.size == values.size) tags else emptyList()
}
