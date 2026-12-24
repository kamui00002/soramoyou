// ⭐️ 検索の条件と、どの形で読んでどこを端末側で絞るかの決め方（Compose と Firebase から離した純粋な Kotlin）
package com.yoshidometoru.soramoyou.feature.search

import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.data.remote.read.SearchCondition

/**
 * 検索の条件 4 つ（iOS: ViewModels/SearchViewModel.swift:18-21 の hashtag・selectedColor・selectedTimeOfDay・selectedSkyType）。
 *
 * @property hashtag 入力欄の文字そのまま。前後の空白は検索の直前に [trimmedHashtag] で除く。先頭の `#` は外さない
 *   （iOS も外さず、`#空` と入れると保存された `空` には当たらない：SearchViewModel.swift:38。入力欄の案内も「#なし」）。
 * @property color 選んだ色（`#0000FF` の形。[com.yoshidometoru.soramoyou.ui.theme.SkyColorPresets] の hex）。
 */
data class SearchCriteria(
    val hashtag: String = "",
    val color: String? = null,
    val timeOfDay: TimeOfDay? = null,
    val skyType: SkyType? = null,
) {
    /** 前後の空白・改行を除いたハッシュタグ（iOS: `trimmingCharacters(in: .whitespacesAndNewlines)`。SearchViewModel.swift:38）。 */
    val trimmedHashtag: String get() = hashtag.trim()

    /** 検索に使うハッシュタグ。空白だけなら null（iOS の hasHashtag が偽）。 */
    val hashtagOrNull: String? get() = trimmedHashtag.ifEmpty { null }

    /** 検索の条件が 1 つでもあるか（iOS: hasSearchCriteria。SearchViewModel.swift:140-145）。 */
    val hasCriteria: Boolean get() = hashtagOrNull != null || color != null || timeOfDay != null || skyType != null
}

/**
 * 1 回の検索の読み方。[condition] で新しい順に [com.yoshidometoru.soramoyou.data.remote.read.QuerySpec.SearchPosts.LIMIT] 件を読み、
 * 残りの条件（null でないもの）を [applySearchFilters] で端末の側で絞る。
 *
 * @property color 端末側で絞る色。null なら絞らない。
 * @property timeOfDay 端末側で絞る時間帯。
 * @property skyType 端末側で絞る空の種類。
 */
data class SearchReadPlan(
    val condition: SearchCondition,
    val color: String? = null,
    val timeOfDay: TimeOfDay? = null,
    val skyType: SkyType? = null,
)

/**
 * 条件から、読み方を決める。条件が 1 つも無ければ null（読まない）。
 *
 * | 条件                      | 読む形                | 端末側で絞る                |
 * |---------------------------|-----------------------|-----------------------------|
 * | ハッシュタグ（＋何でも）  | Hashtag               | 色・時間帯・空の種類        |
 * | 色（＋時間帯・空の種類）  | Color                 | 時間帯・空の種類            |
 * | 時間帯（＋空の種類）      | ByTimeOfDay           | 空の種類                    |
 * | 空の種類だけ              | BySkyType             | なし                        |
 *
 * 優先の順（ハッシュタグ → 色 → 時間帯 → 空の種類）は、iOS の PostQueryBuilder.swift:42-79 が「ハッシュタグがあれば色は問い合わせに入れず
 * 端末で絞る（配列の包含は 1 回の問い合わせに 1 つだけ）」と決めている順と同じ。iOS は時間帯・空の種類を問い合わせに足すが、その組み合わせの
 * インデックスは無い（ハッシュタグ＋時間帯など）か Android の問い合わせの形に無い（色＋時間帯など）ので、読んだ後に端末で絞る
 * （利用者の決定 2026-12-23：「ハッシュタグがあれば、タグで新しい 50 件を読んで端末側で絞る」）。
 * 画面から届く組み合わせは、単独の 4 つと、「チップを選んでからハッシュタグを足す」の 3 つだけ（チップを押すと他の条件は消える）。
 */
fun searchPlanOf(criteria: SearchCriteria): SearchReadPlan? {
    val tag = criteria.hashtagOrNull
    val color = criteria.color
    val timeOfDay = criteria.timeOfDay
    val skyType = criteria.skyType
    return when {
        tag != null -> SearchReadPlan(SearchCondition.Hashtag(tag), color = color, timeOfDay = timeOfDay, skyType = skyType)
        color != null -> SearchReadPlan(SearchCondition.Color(color), timeOfDay = timeOfDay, skyType = skyType)
        timeOfDay != null -> SearchReadPlan(SearchCondition.ByTimeOfDay(timeOfDay), skyType = skyType)
        skyType != null -> SearchReadPlan(SearchCondition.BySkyType(skyType))
        else -> null
    }
}

/**
 * 読んだ投稿を、[plan] の端末側の条件で絞る。投稿の値は他人が書いたものなので、無い・読めない値の投稿は条件に合わない扱い
 * （iOS: PostQueryBuilder.swift:153 は `skyColors?.contains(...) ?? false`）。
 *
 * 色の距離で絞る処理（iOS の ColorMatching。閾値 0.3）は写さない。完全一致で当たった投稿は、その色との距離が 0 で必ず残るので、何も除かない
 * （ColorMatching.swift:80-86）。
 */
fun applySearchFilters(posts: List<PostView>, plan: SearchReadPlan): List<PostView> {
    val color = plan.color
    val timeOfDay = plan.timeOfDay
    val skyType = plan.skyType
    return posts.filter { post ->
        (color == null || post.skyColors?.contains(color) == true) &&
            (timeOfDay == null || post.timeOfDay == timeOfDay) &&
            (skyType == null || post.skyType == skyType)
    }
}

/** 検索の結果の欄に出すもの。 */
enum class SearchContent { NONE, LOADING, ERROR, OFFLINE, EMPTY, LIST }

/**
 * 結果の欄に何を出すか（iOS: SearchView.swift:38・:308-330）。
 * - 条件も読み込み中も結果も無ければ何も出さない
 * - 読み込み中で結果が無い → 読み込み中
 * - 結果が無く条件がある → 0 件（iOS は条件を入れた時点で、まだ検索していなくてもこれを出す）
 * - 結果がある → 一覧
 * iOS は失敗を警告のダイアログで出し、後ろに 0 件の表示が残る。Android は結果の欄に失敗の表示と再試行を出す
 * （失敗で結果が空のときだけ。オフラインで失敗したときはオフラインの表示）。
 */
fun searchContentOf(state: SearchUiState): SearchContent = when {
    state.results.isNotEmpty() -> SearchContent.LIST
    state.isLoading -> SearchContent.LOADING
    state.error != null -> if (state.failedWhileOffline) SearchContent.OFFLINE else SearchContent.ERROR
    state.criteria.hasCriteria -> SearchContent.EMPTY
    else -> SearchContent.NONE
}
