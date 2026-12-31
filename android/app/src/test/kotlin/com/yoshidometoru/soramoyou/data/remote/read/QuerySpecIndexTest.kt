// ⭐️ 読み取り口の全ての問い合わせの形が、firestore.indexes.json に今あるインデックスで動くことの単体テスト（組1）
package com.yoshidometoru.soramoyou.data.remote.read

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * Firestore のエミュレータは、複合インデックスが無くても問い合わせを通してしまう。本番だけで失敗するのを防ぐため、
 * 展開した計画（[QueryPlan]）に要るインデックスを、リポジトリの直下の firestore.indexes.json と突き合わせる。
 *
 * 要るかどうかの決まり（ここで見る範囲）：
 * - 並び順も範囲も無く、等値の条件だけ → 自動の単一フィールドのインデックスで足りる
 * - 条件が無く、範囲と並び順が同じ 1 つの項目だけ → 同じく足りる
 * - 「どれかと等しい」（`in`）は等値と、「どれかを含む」（`array-contains-any`）は「配列に含む」と同じインデックスを使う（公式文書の index-overview）
 * - それ以外 → 等値と「配列に含む」の項目（順は問わない）の後に、並び順の項目が続く複合インデックスが、そのままの形で 1 つ要る
 *
 * Firestore は複数のインデックスを組み合わせて答えることもあるが、それに頼る形は「当たらない」とみなす（厳しい側に倒す）。
 */
class QuerySpecIndexTest {

    /** 複合インデックス 1 つ。[fields] は（項目名, `ASCENDING`・`DESCENDING`・`CONTAINS`）の並び。 */
    private data class Index(val collection: String, val scope: String, val fields: List<Pair<String, String>>)

    private val indexes: List<Index> by lazy { parse(indexFile().readText()) }

    private fun indexFile(): File {
        // :app の単体テストの作業ディレクトリは android/app。リポジトリの直下は 2 つ上
        val file = File(System.getProperty("user.dir"), "../../firestore.indexes.json")
        assertTrue(file.isFile, "firestore.indexes.json が見つからない: ${file.canonicalPath}")
        return file
    }

    /** JSON の読み取りの部品は依存に無いので、このファイルの決まった形だけを読む。読み落としは、件数を比べるテストで気づく。 */
    private fun parse(json: String): List<Index> =
        INDEX.findAll(json).map { index ->
            val (collection, scope, fields) = index.destructured
            Index(collection, scope, FIELD.findAll(fields).map { it.groupValues[1] to it.groupValues[3] }.toList())
        }.toList()

    /** [plan] が、今あるインデックス（自動の単一フィールドのものを含む）で動くか。 */
    private fun isServed(plan: QueryPlan, indexes: List<Index> = this.indexes): Boolean {
        val filters = plan.equalTo.map { it.first to "ASCENDING" } +
            listOfNotNull(
                plan.arrayContains?.let { it.first to "CONTAINS" },
                plan.anyOf?.let { it.field to if (it.match == AnyOf.Match.ARRAY_CONTAINS) "CONTAINS" else "ASCENDING" },
            )
        val hasArray = plan.arrayContains != null || plan.anyOf?.match == AnyOf.Match.ARRAY_CONTAINS
        val sorted = (plan.orderByDescending + listOfNotNull(plan.range?.field)).distinct()
        if (sorted.isEmpty() && !hasArray) return true
        if (filters.isEmpty() && sorted.size == 1) return true
        val order = sorted.map { it to "DESCENDING" }
        return indexes.any { index ->
            index.collection == plan.collection &&
                index.scope == "COLLECTION" &&
                index.fields.size == filters.size + order.size &&
                index.fields.take(filters.size).toSet() == filters.toSet() &&
                index.fields.drop(filters.size) == order
        }
    }

    private val uid = Uid("u1")

    /** 全ての形。中の条件の有無でインデックスが変わるものは、組み合わせを全部並べる。 */
    private val specs: List<QuerySpec> = buildList {
        add(QuerySpec.PublicFeed(after = null))
        add(QuerySpec.OwnPosts(uid, after = null))
        add(QuerySpec.UserPublicPosts(uid, after = null))
        DrainTarget.entries.forEach { add(QuerySpec.DrainByField(it, uid)) }
        OwnedCollection.entries.forEach { add(QuerySpec.AllOwned(it, uid)) }
        for (time in listOf<TimeOfDay?>(null) + TimeOfDay.entries) {
            for (sky in listOf<SkyType?>(null) + SkyType.entries) add(QuerySpec.GalleryPosts(time, sky, after = null))
        }
        add(QuerySpec.GalleryPopular(after = null))
        add(QuerySpec.GalleryColor("#0000FF"))
        add(QuerySpec.LikesInPeriod(FROM, TO))
        add(QuerySpec.SearchPosts(SearchCondition.Hashtag("空")))
        add(QuerySpec.SearchPosts(SearchCondition.Color("#0000FF")))
        add(QuerySpec.SearchPosts(SearchCondition.ByTimeOfDay(TimeOfDay.EVENING)))
        add(QuerySpec.SearchPosts(SearchCondition.BySkyType(SkyType.SUNSET)))
        add(QuerySpec.TagPosts("空", after = null))
        add(QuerySpec.OwnPostsForCalendar(uid))
        FollowListKind.entries.forEach { add(QuerySpec.Follows(it, uid, after = null)) }
        add(QuerySpec.PublicPostsByUsers(listOf(uid), after = null))
        add(QuerySpec.PublicPostsByTags(listOf("空"), after = null))
        add(QuerySpec.LikesOnPosts(listOf(PostId("P1"))))
        add(QuerySpec.Favorites(uid, after = null))
        add(QuerySpec.Comments(PostId("P1"), after = null))
    }

    /** 形の名前。新しい形を足すと、この when が網羅でなくなりコンパイルが止まる（上の一覧にも足させるため）。 */
    private fun nameOf(spec: QuerySpec): String = when (spec) {
        is QuerySpec.PublicFeed -> "PublicFeed"
        is QuerySpec.OwnPosts -> "OwnPosts"
        is QuerySpec.UserPublicPosts -> "UserPublicPosts"
        is QuerySpec.DrainByField -> "DrainByField"
        is QuerySpec.AllOwned -> "AllOwned"
        is QuerySpec.GalleryPosts -> "GalleryPosts"
        is QuerySpec.GalleryPopular -> "GalleryPopular"
        is QuerySpec.GalleryColor -> "GalleryColor"
        is QuerySpec.LikesInPeriod -> "LikesInPeriod"
        is QuerySpec.SearchPosts -> "SearchPosts"
        is QuerySpec.TagPosts -> "TagPosts"
        is QuerySpec.OwnPostsForCalendar -> "OwnPostsForCalendar"
        is QuerySpec.Follows -> "Follows"
        is QuerySpec.PublicPostsByUsers -> "PublicPostsByUsers"
        is QuerySpec.PublicPostsByTags -> "PublicPostsByTags"
        is QuerySpec.LikesOnPosts -> "LikesOnPosts"
        is QuerySpec.Favorites -> "Favorites"
        is QuerySpec.Comments -> "Comments"
    }

    /**
     * 閉じた集合 [sealedType] の中に書いてある実装クラス。上の一覧（[specs]）から作らないので、形だけを足して一覧に足し忘れると食い違う。
     * 見えるのは、型の中に入れ子で書いた実装だけ（今は QuerySpec も SearchCondition も全部が入れ子。外に書いた実装は拾えない）。
     */
    private fun implementationsOf(sealedType: Class<*>): Set<Class<*>> =
        sealedType.declaredClasses.filter { it != sealedType && sealedType.isAssignableFrom(it) }.toSet()

    @Test
    fun `一覧には、QuerySpecとSearchConditionの実装クラスが1つ残らず入っている`() {
        val forms = implementationsOf(QuerySpec::class.java)
        val conditions = implementationsOf(SearchCondition::class.java)
        assertTrue(forms.isNotEmpty() && conditions.isNotEmpty(), "実装クラスを 1 つも見つけられていない（空と比べて通っていないか）")

        assertEquals(forms, specs.map { it.javaClass }.toSet<Class<*>>(), "一覧に足していない問い合わせの形がある")
        assertEquals(
            conditions,
            specs.filterIsInstance<QuerySpec.SearchPosts>().map { it.condition.javaClass }.toSet<Class<*>>(),
            "一覧に足していない検索の条件がある",
        )
    }

    @Test
    fun `インデックスのファイルを、1つも読み落とさずに読めている`() {
        val written = Regex("collectionGroup").findAll(indexFile().readText()).count()

        assertTrue(indexes.isNotEmpty(), "インデックスを 1 つも読めていない（空と比べて通っていないか）")
        assertEquals(written, indexes.size, "読めなかったインデックスがある")
        assertTrue(Index("posts", "COLLECTION", listOf("visibility" to "ASCENDING", "createdAt" to "DESCENDING")) in indexes)
        assertTrue(indexes.all { it.fields.size >= 2 }, "項目を読み落としたインデックスがある: $indexes")
    }

    @Test
    fun `全ての問い合わせの形が、今あるインデックスで動く`() {
        assertEquals(18, specs.map(::nameOf).toSet().size, "確かめていない形がある")

        val unserved = specs.filterNot { isServed(DefaultFirestoreReader.planOf(it)) }
        assertEquals(emptyList(), unserved, "インデックスの無い問い合わせの形がある")
    }

    @Test
    fun `陽性対照：インデックスの無い形を、動くとは言わない`() {
        val hashtag = plan(QuerySpec.SearchPosts(SearchCondition.Hashtag("空")))
        val popular = plan(QuerySpec.GalleryPopular(after = null))
        val likes = plan(QuerySpec.LikesInPeriod(FROM, TO))
        // もとの形は動く（下の false が、変えた所によるものだと言えるように）
        listOf(hashtag, popular, likes).forEach { assertTrue(isServed(it), "$it") }

        // iOS が作るが、組み合わせのインデックスが無い形（ハッシュタグ＋時間帯）
        assertFalse(isServed(hashtag.copy(equalTo = hashtag.equalTo + ("timeOfDay" to "evening"))))
        // 人気の並びの絞り込み
        assertFalse(isServed(popular.copy(equalTo = popular.equalTo + ("skyType" to "sunset"))))
        // 期間のいいねに等値の条件を足した形
        assertFalse(isServed(likes.copy(equalTo = listOf("postId" to "P1"))))
        // 公開範囲の条件を外した形
        assertFalse(isServed(hashtag.copy(equalTo = emptyList())))
        // インデックスが 1 つも無ければ、複合の要る形は動かない
        assertFalse(isServed(hashtag, indexes = emptyList()))
    }

    /** 今あるインデックスから、[collection] の [fields] の 1 つを抜いたもの。抜けていなければ失敗させる（空振りで通らないように）。 */
    private fun indexesWithout(collection: String, vararg fields: Pair<String, String>): List<Index> {
        val target = Index(collection, "COLLECTION", fields.toList())
        assertTrue(target in indexes, "抜くインデックスが見つからない: $target")
        return indexes - target
    }

    @Test
    fun `陽性対照：「どれかに当たる」条件の項目を、インデックスの突き合わせで見落とさない`() {
        val byUsers = plan(QuerySpec.PublicPostsByUsers(listOf(uid), after = null))
        val byTags = plan(QuerySpec.PublicPostsByTags(listOf("空"), after = null))
        val likes = plan(QuerySpec.LikesOnPosts(listOf(PostId("P1"))))
        val comments = plan(QuerySpec.Comments(PostId("P1"), after = null))
        // もとの形は動く（下の false が、変えた所によるものだと言えるように）
        listOf(byUsers, byTags, likes, comments).forEach { assertTrue(isServed(it), "$it") }

        // 条件を見落とすと、公開の投稿の並びだけのインデックスに当たって「動く」になる
        val withoutUsers = indexesWithout("posts", "visibility" to "ASCENDING", "userId" to "ASCENDING", "createdAt" to "DESCENDING")
        assertFalse(isServed(byUsers, withoutUsers))
        val withoutTags = indexesWithout("posts", "visibility" to "ASCENDING", "hashtags" to "CONTAINS", "createdAt" to "DESCENDING")
        assertFalse(isServed(byTags, withoutTags))
        // 並び順を足すと複合インデックスが要る
        assertFalse(isServed(likes.copy(orderByDescending = listOf("createdAt"))))
        val withoutComments = indexesWithout("comments", "postId" to "ASCENDING", "createdAt" to "DESCENDING")
        assertFalse(isServed(comments, withoutComments))
    }

    // ── 展開した形（条件・並び・件数。iOS の出どころは QuerySpec の各形の説明） ──

    private fun plan(spec: QuerySpec): QueryPlan = DefaultFirestoreReader.planOf(spec)

    /** 公開の投稿を [orderBy] の大きい順に読む計画。 */
    private fun publicPosts(limit: Int?, after: RawCursor? = null, orderBy: String = "createdAt"): QueryPlan =
        QueryPlan("posts", listOf("visibility" to "public"), listOf(orderBy), limit, after)

    @Test
    fun `ギャラリーの新着は、選んだ絞り込みだけを足して、30件ずつ新しい順に読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        val base = publicPosts(limit = 30, after = cursor)

        assertEquals(base, plan(QuerySpec.GalleryPosts(null, null, cursor)))
        assertEquals(
            base.copy(equalTo = base.equalTo + ("timeOfDay" to "morning")),
            plan(QuerySpec.GalleryPosts(TimeOfDay.MORNING, null, cursor)),
        )
        assertEquals(
            base.copy(equalTo = base.equalTo + ("skyType" to "storm")),
            plan(QuerySpec.GalleryPosts(null, SkyType.STORM, cursor)),
        )
        assertEquals(
            base.copy(equalTo = base.equalTo + ("timeOfDay" to "night") + ("skyType" to "clear")),
            plan(QuerySpec.GalleryPosts(TimeOfDay.NIGHT, SkyType.CLEAR, cursor)),
        )
    }

    @Test
    fun `ギャラリーの人気はいいねの多い順に30件ずつ、色で探すは件数の上限なしで読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(publicPosts(limit = 30, after = cursor, orderBy = "likesCount"), plan(QuerySpec.GalleryPopular(cursor)))
        assertEquals(publicPosts(limit = null).copy(arrayContains = "skyColors" to "#FFC0CB"), plan(QuerySpec.GalleryColor("#FFC0CB")))
    }

    @Test
    fun `ランキングの元のいいねは、期間の両端を含めて新しい順に3000件まで読む`() {
        assertEquals(
            QueryPlan(
                collection = "likes",
                equalTo = emptyList(),
                orderByDescending = listOf("createdAt"),
                limit = 3000,
                after = null,
                range = InstantRange("createdAt", FROM, TO),
            ),
            plan(QuerySpec.LikesInPeriod(FROM, TO)),
        )
    }

    @Test
    fun `検索は公開の投稿だけを、選んだ条件1つで、新しい順に50件まで読む`() {
        val base = publicPosts(limit = 50)
        assertEquals(base.copy(arrayContains = "hashtags" to "空"), plan(QuerySpec.SearchPosts(SearchCondition.Hashtag("空"))))
        assertEquals(base.copy(arrayContains = "skyColors" to "#FF0000"), plan(QuerySpec.SearchPosts(SearchCondition.Color("#FF0000"))))
        assertEquals(
            base.copy(equalTo = base.equalTo + ("timeOfDay" to "afternoon")),
            plan(QuerySpec.SearchPosts(SearchCondition.ByTimeOfDay(TimeOfDay.AFTERNOON))),
        )
        assertEquals(
            base.copy(equalTo = base.equalTo + ("skyType" to "sunrise")),
            plan(QuerySpec.SearchPosts(SearchCondition.BySkyType(SkyType.SUNRISE))),
        )
    }

    @Test
    fun `タグ詳細は公開の投稿を20件ずつ、カレンダーは自分の投稿を公開範囲で絞らずに1000件まで読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            publicPosts(limit = 20, after = cursor).copy(arrayContains = "hashtags" to "Sky"),
            plan(QuerySpec.TagPosts("Sky", cursor)),
        )
        assertEquals(
            QueryPlan("posts", listOf("userId" to "u1"), listOf("createdAt"), limit = 1000, after = null),
            plan(QuerySpec.OwnPostsForCalendar(uid)),
        )
    }

    @Test
    fun `フォロワーの一覧はfolloweeId、フォロー中の一覧はfollowerIdが持ち主のものを、30件ずつ新しい順に読む`() {
        // iOS の fetchFollowers・fetchFollowing と同じ向き。項目名は、取り違えに気づけるようにここへ直接書く
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            QueryPlan("follows", listOf("followeeId" to "u1"), listOf("createdAt"), limit = 30, after = cursor),
            plan(QuerySpec.Follows(FollowListKind.FOLLOWERS, uid, cursor)),
        )
        assertEquals(
            QueryPlan("follows", listOf("followerId" to "u1"), listOf("createdAt"), limit = 30, after = null),
            plan(QuerySpec.Follows(FollowListKind.FOLLOWING, uid, after = null)),
        )
        // follows の list は 50 件を超える取得を断られる
        assertTrue(QuerySpec.Follows.PAGE_SIZE <= 50)
    }

    @Test
    fun `人で絞る公開投稿は、公開範囲と投稿者のどれかで、20件ずつ新しい順に読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            publicPosts(limit = 20, after = cursor).copy(anyOf = AnyOf("userId", listOf("u1", "u2"), AnyOf.Match.EQUALS)),
            plan(QuerySpec.PublicPostsByUsers(listOf(Uid("u1"), Uid("u2")), cursor)),
        )
    }

    @Test
    fun `タグで絞る公開投稿は、公開範囲とタグのどれかで、タグの文字を変えずに20件ずつ新しい順に読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            publicPosts(limit = 20, after = cursor).copy(anyOf = AnyOf("hashtags", listOf("Sky", " 夕焼け "), AnyOf.Match.ARRAY_CONTAINS)),
            plan(QuerySpec.PublicPostsByTags(listOf("Sky", " 夕焼け "), cursor)),
        )
    }

    @Test
    fun `投稿たちへのいいねは、並び順を付けずに500件まで読む`() {
        assertEquals(
            QueryPlan(
                collection = "likes",
                equalTo = emptyList(),
                orderByDescending = emptyList(),
                limit = 500,
                after = null,
                anyOf = AnyOf("postId", listOf("P1", "P2"), AnyOf.Match.EQUALS),
            ),
            plan(QuerySpec.LikesOnPosts(listOf(PostId("P1"), PostId("P2")))),
        )
    }

    @Test
    fun `お気に入りは、自分のusersの下のfavoritesを、条件なしで30件ずつ保存の新しい順に読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            QueryPlan("users/u1/favorites", emptyList(), listOf("createdAt"), limit = 30, after = cursor),
            plan(QuerySpec.Favorites(uid, cursor)),
        )
    }

    @Test
    fun `コメントは、その投稿のものを20件ずつ新しい順に読む`() {
        val cursor = RawCursor("前のページの最後の1件")
        assertEquals(
            QueryPlan("comments", listOf("postId" to "P1"), listOf("createdAt"), limit = 20, after = cursor),
            plan(QuerySpec.Comments(PostId("P1"), cursor)),
        )
    }

    private companion object {
        val FROM: Instant = Instant.parse("2026-12-16T00:00:00Z")
        val TO: Instant = Instant.parse("2026-12-23T00:00:00Z")

        /** インデックス 1 つ（コレクション・範囲・項目の並び）。 */
        val INDEX = Regex(
            """"collectionGroup":\s*"(\w+)",\s*"queryScope":\s*"(\w+)",\s*"fields":\s*\[(.*?)\]""",
            RegexOption.DOT_MATCHES_ALL,
        )

        /** 項目 1 つ（項目名・並びか配列か・その値）。 */
        val FIELD = Regex(""""fieldPath":\s*"(\w+)",\s*"(order|arrayConfig)":\s*"(\w+)""")
    }
}
