// ⭐️ 検索とタグ詳細の行き先（型安全ルート）（組1）
package com.yoshidometoru.soramoyou.feature.search

import kotlinx.serialization.Serializable

/** 検索（下のタブの一番上の画面。iOS: Views/SearchView.swift）。 */
@Serializable
data object SearchRoute

/**
 * タグ詳細（そのハッシュタグの投稿の一覧。iOS: Views/TagDetailView.swift）。作るのは [tagDetailRouteOf] だけにする。
 *
 * @property tag `#` を含まない、投稿に保存されたままの文字。小文字にしたり空白を除いたりしない
 *   （array-contains は完全一致なので、変えると投稿に当たらない：TagFeedService.swift:11-13）。
 */
@Serializable
data class TagDetailRoute(val tag: String)

/**
 * [tag] のタグ詳細の行き先。空のタグなら null（開かない）。
 * タグは他人が書いた投稿の値で、空の文字も入りうる。行き先の道の一部になる値なので、空だと行き先が見つからずに落ちるおそれがある。
 */
fun tagDetailRouteOf(tag: String): TagDetailRoute? = if (tag.isBlank()) null else TagDetailRoute(tag)
