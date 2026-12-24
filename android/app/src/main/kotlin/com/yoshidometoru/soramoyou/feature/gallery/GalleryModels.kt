// ⭐️ ギャラリーの探索状態と表示の計算（Compose と Firebase から離した純粋な Kotlin。iOS: ViewModels/GalleryViewModel.swift・Views/GalleryView.swift ほか）
package com.yoshidometoru.soramoyou.feature.gallery

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.AuthorDisplay
import com.yoshidometoru.soramoyou.data.model.PostView
import kotlin.math.sqrt

/**
 * ギャラリーの並び替え順（iOS: GalleryViewModel.swift の GallerySortOrder）。
 * 新着・人気はサーバーの並び替え、週間・月間は「期間中に押されたいいね」を端末で集計した順位。
 *
 * @property analyticsValue 計測（`gallery_sort_changed` の `sort`）に送る値。
 * @property rankingPeriod ランキングの集計期間（ランキング以外は null）。
 */
enum class GallerySortOrder(val analyticsValue: String, val rankingPeriod: RankingPeriod?) {
    NEWEST("newest", null),
    POPULAR("popular", null),
    WEEKLY_RANKING("weekly_ranking", RankingPeriod.WEEKLY),
    MONTHLY_RANKING("monthly_ranking", RankingPeriod.MONTHLY),
}

/** 写真の並べ方。グリッドは正方形、モザイクは写真の縦横比そのまま（iOS: GalleryLayoutMode）。 */
enum class GalleryLayoutMode { GRID, MOSAIC }

/**
 * 探索ヘッダーで選んでいる条件（時間帯・空の種類・並び順・色）と、その切り替えの決まり。
 * iOS の GalleryViewModel の selectTimeOfDay・selectSkyType・setSortOrder・selectColor（GalleryViewModel.swift:262-317）を、
 * 状態を書き換えない関数にしたもの。
 *
 * 決まり：
 * - 同じ値の再選択で解除する（時間帯・空の種類・色）
 * - 色で探すと、時間帯・空の種類は外れ、並び順は新着に戻る（色の検索は絞り込み・並び替えと排他）
 * - 時間帯・空の種類・並び順を選ぶと、色は外れる
 * - 時間帯と空の種類は互いを外さない（両方同時に選べる）
 * - 絞り込み中は、並び順を新着以外に変えられない。見かけの並び順は新着に固定するが、選んでいた並び順は残し、絞り込みを外すと戻る
 */
data class GallerySelection(
    val timeOfDay: TimeOfDay? = null,
    val skyType: SkyType? = null,
    val sortOrder: GallerySortOrder = GallerySortOrder.NEWEST,
    /** 選んでいる色（`#0000FF` の形。null＝色で探すモードではない）。 */
    val color: String? = null,
) {
    /** 時間帯・空の種類のどちらかで絞り込み中か。 */
    val hasActiveFilter: Boolean get() = timeOfDay != null || skyType != null

    /** 色で探すモードか。 */
    val isColorMode: Boolean get() = color != null

    /**
     * 実際に適用される並び順。絞り込み中は新着に固定する（人気・ランキングとも）。
     * 「絞り込み × 人気順」の複合インデックスを増やさないための割り切り（iOS: GalleryViewModel.swift:176-185）。
     */
    val effectiveSortOrder: GallerySortOrder get() = if (hasActiveFilter) GallerySortOrder.NEWEST else sortOrder

    /** 表示中のランキングの期間（ランキングを出していなければ null）。 */
    val rankingPeriod: RankingPeriod? get() = effectiveSortOrder.rankingPeriod

    /** 週間・月間ランキングを表示中か。 */
    val isRankingMode: Boolean get() = rankingPeriod != null

    /** 時間帯 [value] を選ぶ（いま選んでいる値と同じなら解除）。 */
    fun toggledTimeOfDay(value: TimeOfDay): GallerySelection =
        copy(timeOfDay = if (timeOfDay == value) null else value, color = null)

    /** 空の種類 [value] を選ぶ（いま選んでいる値と同じなら解除）。 */
    fun toggledSkyType(value: SkyType): GallerySelection =
        copy(skyType = if (skyType == value) null else value, color = null)

    /** 並び順 [order] を選ぶ。絞り込み中に新着以外を選ぶことはできないので、そのときは null（何も変えない）。 */
    fun withSortOrder(order: GallerySortOrder): GallerySelection? =
        if (order != GallerySortOrder.NEWEST && hasActiveFilter) null else copy(sortOrder = order, color = null)

    /** 色 [hex] を選ぶ（いま選んでいる色と同じなら解除）。選ぶと絞り込みは外れ、並び順は新着に戻る。 */
    fun toggledColor(hex: String): GallerySelection =
        if (color == hex) {
            copy(color = null)
        } else {
            copy(timeOfDay = null, skyType = null, sortOrder = GallerySortOrder.NEWEST, color = hex)
        }
}

/** 空の状態の文言の種類（iOS: GalleryView.swift:43-65 の emptyStateType）。 */
enum class GalleryEmptyKind { RANKING, FILTERED, PLAIN }

/** 空のときに出す文言の種類。ランキング → 絞り込み・色 → ふつう、の順で決める（iOS と同じ）。 */
fun galleryEmptyKindOf(selection: GallerySelection): GalleryEmptyKind = when {
    selection.isRankingMode -> GalleryEmptyKind.RANKING
    selection.hasActiveFilter || selection.isColorMode -> GalleryEmptyKind.FILTERED
    else -> GalleryEmptyKind.PLAIN
}

/**
 * 写真の縦横比（幅 ÷ 高さ）。モザイクのセルの高さを決める。極端なパノラマ・縦長でレイアウトが崩れないよう、
 * 表示上の比を 0.6〜1.7 に丸める。寸法が欠けている・0 以下の旧投稿は 1.0（正方形）。
 * 他人が書いた値なので、null・0・負・極端に大きい値でも例外にしない（iOS: GalleryView.swift:454-461 の thumbnailAspectRatio）。
 */
fun thumbnailAspectRatio(post: PostView): Float {
    val image = post.images.firstOrNull() ?: return 1f
    val width = image.width
    val height = image.height
    if (width == null || height == null || width <= 0L || height <= 0L) return 1f
    val ratio = width.toDouble() / height.toDouble()
    // 巨大な値同士の割り算で NaN や無限大になることは無い（height >= 1）が、念のため有限でなければ 1.0
    if (!ratio.isFinite()) return 1f
    return ratio.coerceIn(MIN_ASPECT_RATIO, MAX_ASPECT_RATIO).toFloat()
}

private const val MIN_ASPECT_RATIO = 0.6
private const val MAX_ASPECT_RATIO = 1.7

/**
 * 写真の列数。iOS は横幅が広い（iPad）なら 5 列、縦が狭い（横向きの iPhone）なら 4 列、それ以外（縦向きの iPhone）は 3 列
 * （GalleryView.swift:23-31）。Android では、高さ 480dp 未満を縦が狭い、幅 600dp 以上を横幅が広い、として同じ決め方にする。
 */
fun galleryColumnCount(widthDp: Int, heightDp: Int): Int = when {
    heightDp < COMPACT_HEIGHT_DP -> 4
    widthDp >= REGULAR_WIDTH_DP -> 5
    else -> 3
}

private const val COMPACT_HEIGHT_DP = 480
private const val REGULAR_WIDTH_DP = 600

/**
 * [existing] の後ろに [incoming] を足す。同じ投稿 ID が既にあれば足さない（人気順は、ページの間で順位が動くので同じ投稿が 2 回届きうる。
 * 一覧の鍵が重なると描画が落ちるため、同じ投稿を二重に並べない）。[incoming] の中の重複も 1 件にする。
 */
fun mergeDistinctPosts(existing: List<PostView>, incoming: List<PostView>): List<PostView> {
    val seen = existing.mapTo(HashSet()) { it.postId }
    return existing + incoming.filter { seen.add(it.postId) }
}

/** [posts] から同じ投稿 ID の 2 件目以降を除く（先に出たものを残す）。 */
fun distinctPosts(posts: List<PostView>): List<PostView> = mergeDistinctPosts(emptyList(), posts)

/**
 * 表示中の一覧 [existing] に、いま作った投稿 [createdId] の 1 件だけを差し込む。中身は、読み直したページ [fresh] のものを使う。
 * 既にある投稿は動かさず、消さず、ほかの人の新しい投稿も足さない（見ている人の並びを勝手に変えないため）。
 *
 * 置く所は、[fresh] の中で前にある投稿のうち、一覧にもあるいちばん近いものの直後。前に無ければ先頭（新着・色ではふつう先頭になる）。
 * [atHead] が true なら、必ず先頭（シャッフル中は、読み直したページの順が一覧の順と関係ないため）。
 * 既に一覧にあるとき・[fresh] に無いとき（条件に当たらない・人気順の後ろの方）は、[existing] をそのまま返す。
 */
fun insertCreatedPost(existing: List<PostView>, fresh: List<PostView>, createdId: PostId, atHead: Boolean): List<PostView> {
    if (existing.any { it.postId == createdId }) return existing
    val freshIndex = fresh.indexOfFirst { it.postId == createdId }
    if (freshIndex < 0) return existing
    val created = fresh[freshIndex]
    if (atHead) return listOf(created) + existing
    val positions = existing.withIndex().associate { (index, post) -> post.postId to index }
    val previous = fresh.subList(0, freshIndex).asReversed().firstNotNullOfOrNull { positions[it.postId] } ?: -1
    return existing.subList(0, previous + 1) + created + existing.subList(previous + 1, existing.size)
}

/**
 * 「色で探す」の端末側の絞り込み（iOS: Utils/ColorMatching.swift）。サーバーは色を完全一致で探した後、
 * 投稿の色のどれかが選んだ色から RGB の距離 [threshold] 以内のものだけを残す（ギャラリーは 0.3。GalleryViewModel.swift:101）。
 */
object ColorMatching {

    /** ギャラリーの色検索のしきい値（iOS: GalleryViewModel.colorThreshold）。 */
    const val GALLERY_THRESHOLD: Double = 0.3

    /**
     * `#FF0000` または `FF0000` を RGB（各 0.0〜1.0）に直す。前後の空白は除く。6 桁の 16 進数でなければ null
     * （iOS: hexToRGB。ColorMatchingTests の期待と同じ）。
     */
    fun hexToRgb(hex: String): Triple<Double, Double, Double>? {
        val sanitized = hex.trim().replace("#", "")
        if (sanitized.length != 6 || !sanitized.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) return null
        val value = sanitized.toInt(16)
        return Triple(
            ((value shr 16) and 0xFF) / 255.0,
            ((value shr 8) and 0xFF) / 255.0,
            (value and 0xFF) / 255.0,
        )
    }

    /** 2 つの RGB のユークリッド距離（0.0〜√3）。 */
    fun distance(first: Triple<Double, Double, Double>, second: Triple<Double, Double, Double>): Double {
        val dr = first.first - second.first
        val dg = first.second - second.second
        val db = first.third - second.third
        return sqrt(dr * dr + dg * dg + db * db)
    }

    /**
     * [posts] を [targetColor] との距離で絞る。投稿の色のどれかが [threshold] 以内なら残す。
     * 投稿の色が無い（null）投稿は除く。[targetColor] が色として読めなければ、絞らずにそのまま返す。
     */
    fun filterPostsByDistance(posts: List<PostView>, targetColor: String, threshold: Double): List<PostView> {
        val target = hexToRgb(targetColor) ?: return posts
        return posts.filter { post ->
            val colors = post.skyColors ?: return@filter false
            colors.any { color ->
                val rgb = hexToRgb(color) ?: return@any false
                distance(target, rgb) <= threshold
            }
        }
    }
}

/** 順位のメダル（1〜3 位）。色は順位で決める＝表示の位置ではない（同数の 1 位が 2 件なら 2 件とも金。iOS: RankingMedal）。 */
enum class RankMedal {
    GOLD, SILVER, BRONZE;

    companion object {
        /** 順位からメダルを決める。1〜3 位以外は null。 */
        fun of(rank: Int): RankMedal? = when (rank) {
            1 -> GOLD
            2 -> SILVER
            3 -> BRONZE
            else -> null
        }
    }
}

/**
 * ランキングに出す投稿者名。未取得・取得失敗・空・空白だけの名前は「ユーザー」（iOS: RankingDisplayText.authorName）。
 * 前後の空白は除く。
 */
fun rankingAuthorName(author: AuthorDisplay?): String {
    val name = author?.name?.trim().orEmpty()
    return name.ifEmpty { AuthorDisplay.FALLBACK_NAME }
}

/**
 * ランキングの副題。場所（ランドマーク → 市区町村 → 都道府県の順で、最初にある 1 つ）→ キャプションの順で、最初にあるもの
 * （iOS: RankingDisplayText.subtitle）。空白だけの場所は無いものとして飛ばす。キャプションは、1 行で読めるよう
 * 改行（空行を含む）を空白 1 つでつなぐ。何も無ければ null。
 *
 * ⚠️ Android の PostView は位置情報を持たないので、画面は [placeCandidates] に空のリストを渡し、いまはキャプションだけになる。
 *
 * @param placeCandidates 場所の候補（具体的なものから順に）。
 */
fun rankingSubtitle(placeCandidates: List<String?>, caption: String?): String? {
    placeCandidates.firstNotNullOfOrNull { it?.trim()?.takeIf(String::isNotEmpty) }?.let { return it }
    val trimmed = caption?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    // 行そのものは整えない（iOS も、空白だけの行を除いてそのままつなぐ）
    return trimmed.lines().filter { it.isNotBlank() }.joinToString(" ")
}

/** 一覧の項目の鍵。投稿 ID に印を付け、画面の固定の項目（見出し・末尾）と投稿 ID が偶然同じ文字でも重ならないようにする。 */
fun galleryPostKey(postId: PostId): String = "post:${postId.value}"
