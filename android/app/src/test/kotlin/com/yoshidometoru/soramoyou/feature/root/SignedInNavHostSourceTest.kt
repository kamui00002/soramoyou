// ⭐️ ログイン後のナビゲーションの、二度押しの守り（戻る・閉じる・開く）と、ログアウトで画面の ViewModel を捨てる owner のソース検査（レビュー R04・R23）
package com.yoshidometoru.soramoyou.feature.root

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 二度押し（出ていく画面がフェードの間も押せる）で戻る履歴が空になることと、ログアウトの後に画面の ViewModel が残ることは、
 * JVM の単体テストでは再現できない（:app に Compose の UI テストは無い。端末では「投稿完了の OK を連打」「詳細の戻るを連打」と、
 * ログアウトしてログインし直す流れを見る）。そこで SoramoyouApp.kt の書き方を固定する（AccountDeletionScreenLayoutTest と同じ考え方）。
 *
 * - 利用者が押す戻る・閉じるは守り（popFrom）を通す。LaunchedEffect の中の自動の閉じる 4 か所も同じ
 *   （組1 で下のタブを足し、処理の途中で別のタブへ移れるようになったため。組1 の前は、自動の閉じるだけ守りを通していなかった）
 * - 利用者が押す開くは守り（navigateFrom）を通す。守りを通さない開くは無い
 * - 守りは「その画面がまだ戻る履歴の一番上か」を id で比べてから戻す・開く
 * - 本文で NavController（navController）に触るのは、守り・NavHost に渡す引数・機能ごとの行き先の組み立てに渡す
 *   1 行ずつだけ。navigateUp()・
 *   関数の参照（::popBackStack）・別の名前に入れる、のような `popBackStack(`・`navigate(` の文字列に当たらない書き方も、
 *   名前の出現を許すものだけに限ることで拾う（レビュー 4 回目 Q19）
 * - NavHost は、ログイン中だけの ViewModelStoreOwner の下に置く
 *
 * - 機能ごとの行き先（feature の下の XxxNavGraph.kt）も同じ検査の対象にする：NavController に触るのは、引数の宣言と守りだけ。
 *   ファイルは名前で探すので、足した NavGraph も検査に入る（数の表に無いファイルがあれば赤になる）
 *
 * 守りを通す数は、本文から計算せずに数で書く。0 件だけを見ると、守りごと消しても通ってしまうため。押す操作のある画面を足したら、この数を直す。
 * - SoramoyouApp.kt の戻る・閉じる 9：投稿・詳細・プロフィール（上に開いたときだけ）・プロフィール編集・他人のプロフィール・設定・
 *   ブロック中のユーザー・ご意見・退会
 * - 同じく自動の閉じる 4：消し終えた・投稿者をブロックできた・保存できた・プロフィールの人をブロックできた（[autoCloses]。上の 9 には数えない）
 * - SoramoyouApp.kt の開く 18：ホーム 2（詳細・空図鑑）・詳細 3（自分・他人のプロフィール・タグ詳細）・プロフィール 8（詳細・設定・
 *   空図鑑・反応してくれた人・お気に入り・空カレンダー・編集・フォローの一覧）・他人のプロフィール 2（詳細・フォローの一覧）・設定 3（ブロック中のユーザー・ご意見・退会）。
 *   組1 の前は 12（ホーム 4・詳細 2・プロフィール 2・他人のプロフィール 1・設定 3）で、ホームから投稿・プロフィール・設定の 3 つが減り、
 *   設定の入口がプロフィールへ移り、空カレンダー 2 つとタグ詳細 1 つが増えた。
 *   空図鑑で、ホームの連続日数の行き先が空カレンダーから空図鑑に替わり、プロフィールに 1 つ増えた（13 → 14）。
 *   フォローで、2 つのプロフィールにフォローの一覧が 1 つずつ増えた（14 → 16）。
 *   組4 の土台で、プロフィールに反応してくれた人とお気に入りが増えた（16 → 18）
 * - 機能ごとの NavGraph の数は [featureGraphCounts]
 * 下のタブの切り替えは本文の外（MainTabNavigation.kt）にあるので、MainTabNavigationSourceTest と MainTabTest が見る。
 *
 * 見るのは文字列なので、コメントの中の一致も数える（SignedInNavHost の本文のコメントには、戻す・開く呼び出しの形と
 * navController の名前を書かない）。機能ごとの NavGraph は、コメントを除いてから見る。
 * :app の単体テストの作業ディレクトリはモジュール直下（android/app）なので、`src/main/kotlin` を直接読む。
 */
class SignedInNavHostSourceTest {

    private val appSource = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature/root/SoramoyouApp.kt")

    private val featureSources = File("src/main/kotlin/com/yoshidometoru/soramoyou/feature")

    /** 機能ごとの NavGraph のファイルと、守りを通す（戻る・閉じる, 開く）の数。 */
    private val featureGraphCounts = mapOf(
        "calendar/CalendarNavGraph.kt" to (1 to 1), // 空カレンダーの戻る・投稿の詳細
        "favorites/FavoritesNavGraph.kt" to (1 to 1), // お気に入りの一覧の戻る・投稿の詳細
        "follow/FollowNavGraph.kt" to (1 to 1), // フォローの一覧の戻る・行の人のプロフィール
        "gallery/GalleryNavGraph.kt" to (0 to 1), // 投稿の詳細
        "reaction/ReactionNavGraph.kt" to (1 to 1), // 反応してくれた人の戻る・行の人のプロフィール
        "search/SearchNavGraph.kt" to (1 to 2), // タグ詳細の戻る・検索とタグ詳細から投稿の詳細
        "zukan/ZukanNavGraph.kt" to (1 to 0), // 空図鑑の戻る
    )

    /** 機能ごとの行き先を NavHost に足す 1 行ずつ。行き先の組み立てに NavController を渡すだけなので、この形のままだけ許す。 */
    private val featureGraphCalls =
        listOf("galleryGraph", "searchGraph", "calendarGraph", "zukanGraph", "followGraph", "favoritesGraph", "reactionGraph")
            .map { "$it(container, navController)" }

    /** 自動の閉じる（消し終えた・投稿者をブロックできた・保存できた・プロフィールの人をブロックできた）。この形のまま、守りを通して閉じる。 */
    private val autoCloses = listOf(
        "LaunchedEffect(deleteState.deleted) { if (deleteState.deleted) navController.popFrom(backStackEntry) }",
        "LaunchedEffect(moderation.blockedAuthor) { if (moderation.blockedAuthor != null) navController.popFrom(backStackEntry) }",
        "LaunchedEffect(state.saved) { if (state.saved) navController.popFrom(entry) }",
        "LaunchedEffect(blocking.blockedAuthor) { if (blocking.blockedAuthor != null) navController.popFrom(backStackEntry) }",
    )

    /** 本文で NavController に触ってよいもの（NavHost に渡す引数・守り・機能ごとの行き先の組み立て）。 */
    private val allowedNavUses =
        listOf("NavHost(navController = navController", "navController.popFrom(", "navController.navigateFrom(") + featureGraphCalls

    /** 機能ごとの NavGraph で NavController に触ってよいもの（引数の宣言・守り）。 */
    private val allowedNavUsesInGraph = listOf("navController: NavHostController", "navController.popFrom(", "navController.navigateFrom(")

    /** NavController の名前（ほかの名前の一部には当たらない）。 */
    private val navControllerName = Regex("""\bnavController\b""")

    /** [source] のうち、[marker] の後に最初に現れる `{` から、対応する `}` までの塊（AccountDeletionScreenLayoutTest の同名の補助と同じ）。 */
    private fun blockAfter(source: String, marker: String): String {
        val markerAt = source.indexOf(marker)
        check(markerAt >= 0) { "$marker が見つからない" }
        val begin = source.indexOf('{', markerAt)
        check(begin >= 0) { "$marker の後に { が無い" }
        var depth = 0
        for (i in begin until source.length) {
            when (source[i]) {
                '{' -> depth++
                '}' -> if (--depth == 0) return source.substring(begin, i + 1)
            }
        }
        error("$marker の後の { に対応する } が無い")
    }

    private fun source(): String {
        assertTrue(appSource.isFile, "SoramoyouApp.kt が見つからない: ${appSource.absolutePath}")
        return appSource.readText()
    }

    /** SignedInNavHost の本文（関数の `{` から `}` まで）。 */
    private fun navHostBody(): String = blockAfter(source(), "private fun SignedInNavHost(")

    /** [needle] が重ならずに現れる数。 */
    private fun String.countOf(needle: String): Int = split(needle).size - 1

    /**
     * [body] のうち、NavController に守りを通さずに触る行（触ってよいものを除いても、名前が残る行）。
     * 行ごとに見るので、触ってよいものを途中で折り返して書くと、それも拾う（赤になる側に倒れる）。
     */
    private fun unguardedNavUses(body: String, allowed: List<String> = allowedNavUses): List<String> =
        body.lines().filter { line ->
            navControllerName.containsMatchIn(allowed.fold(line) { rest, use -> rest.replace(use, "") })
        }

    /** コメントを除く（除き方は ScreenNameOncePerEntrySourceTest と同じ。ブロックコメントを先に消す）。 */
    private fun withoutComments(source: String): String =
        source.replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("""//[^\n]*"""), "")

    @Test
    fun `押す戻る・閉じるも、LaunchedEffectの中の自動の閉じる4か所も、守りを通す`() {
        val body = navHostBody()
        val bare = body.lines().filter { "popBackStack(" in it }

        assertEquals(emptyList(), bare, "守りを通さない戻すがある（二度押しや、処理の途中のタブの切り替えで、別の画面が外れる）")
        autoCloses.forEach { effect -> assertTrue(effect in body, "自動の閉じるが無い: $effect") }
        assertEquals(9 + 4, body.countOf("navController.popFrom("), "守りを通す戻る・閉じるの数が合わない（押す戻る・閉じるを守りから外した？）")
    }

    @Test
    fun `押す開くは守りを通し、守りを通さない開くは無い`() {
        val body = navHostBody()
        val bare = body.lines().filter { "navigate(" in it }

        assertEquals(emptyList(), bare, "守りを通さない開くがある（二度押しで同じ画面を 2 枚積む）")
        assertEquals(18, body.countOf("navController.navigateFrom("), "守りを通す開くの数が合わない（押す開くを守りから外した？）")
    }

    @Test
    fun `本文でNavControllerに触るのは、守り・LaunchedEffectの中の自動の閉じる4か所・NavHostの引数だけ`() {
        // 画面を足すときに navigateUp()・::popBackStack・popBackStack<型>・別の名前に入れる、で書くと、上の 2 本の文字列の検査に
        // 当たらず、守りの数も減らないので緑のまま守りを通さない戻る・開くが入る（レビュー 4 回目 Q19）
        assertEquals(emptyList(), unguardedNavUses(navHostBody()), "守りを通さずに NavController に触っている（二度押しで戻る履歴が空になる・同じ画面を 2 枚積む）")
    }

    @Test
    fun `機能ごとの行き先はNavHostの中で1回ずつ足し、そのファイルでもNavControllerに触るのは守りだけ`() {
        val body = navHostBody()
        featureGraphCalls.forEach { call -> assertEquals(1, body.countOf(call), "$call が NavHost の中に 1 か所ではない") }

        // 名前で探すので、数の表に書いていない NavGraph を足すと、ここで気づく
        val graphs = featureSources.walkTopDown().filter { it.isFile && it.name.endsWith("NavGraph.kt") }
            .associate { it.relativeTo(featureSources).invariantSeparatorsPath to withoutComments(it.readText()) }
        assertEquals(featureGraphCounts.keys, graphs.keys, "機能ごとの NavGraph の顔ぶれが、数の表と違う")

        graphs.forEach { (path, code) ->
            assertEquals(emptyList(), unguardedNavUses(code, allowedNavUsesInGraph), "$path が守りを通さずに NavController に触っている")
        }
        assertEquals(
            featureGraphCounts,
            graphs.mapValues { (_, code) -> code.countOf("navController.popFrom(") to code.countOf("navController.navigateFrom(") },
            "機能ごとの NavGraph で、守りを通す（戻る・閉じる, 開く）の数が合わない",
        )
    }

    @Test
    fun `陽性対照：機能ごとのNavGraphの、守りを通さない触り方を検出する`() {
        val code = """
            fun NavGraphBuilder.sampleGraph(container: AppContainer, navController: NavHostController) {
                composable<SampleRoute> { entry ->
                    SampleScreen(onBack = { navController.popFrom(entry) }, onOpen = { navController.navigate(OtherRoute) })
                    Other(navController)
                }
            }
        """.trimIndent()

        assertEquals(
            listOf(
                "SampleScreen(onBack = { navController.popFrom(entry) }, onOpen = { navController.navigate(OtherRoute) })",
                "Other(navController)",
            ),
            unguardedNavUses(code, allowedNavUsesInGraph).map { it.trim() },
        )
    }

    @Test
    fun `陽性対照：守りを通さない触り方を検出し、触ってよいものは拾わない`() {
        val body = """
            NavHost(navController = navController, startDestination = FeedRoute, modifier = modifier) {
                onBack = { navController.popFrom(entry) },
                onOpenPost = { postId -> navController.navigateFrom(entry, PostDetailRoute(postId)) },
                LaunchedEffect(state.saved) { if (state.saved) navController.popFrom(entry) }
                onBack = { navController.navigateUp() },
                onBack = navController::popBackStack,
                onBack = { navController.popBackStack<FeedRoute>(inclusive = false) },
                val nav = navController
                onBack = { navController.popFrom(entry); navController.navigateUp() },
            }
        """.trimIndent()

        assertEquals(
            listOf(
                "onBack = { navController.navigateUp() },",
                "onBack = navController::popBackStack,",
                "onBack = { navController.popBackStack<FeedRoute>(inclusive = false) },",
                "val nav = navController",
                "onBack = { navController.popFrom(entry); navController.navigateUp() },",
            ),
            unguardedNavUses(body).map { it.trim() },
        )
    }

    @Test
    fun `守りは、その画面がまだ戻る履歴の一番上かをidで比べてから戻す・開く`() {
        val source = source()
        val pop = blockAfter(source, "internal fun NavHostController.popFrom(entry: NavBackStackEntry)")
        val open = blockAfter(source, "internal fun <T : Any> NavHostController.navigateFrom(entry: NavBackStackEntry, route: T)")

        assertTrue("if (currentBackStackEntry?.id == entry.id) popBackStack()" in pop, "戻るの守りが一番上の画面かを id で比べていない: $pop")
        assertTrue("if (currentBackStackEntry?.id == entry.id) navigate(route)" in open, "開くの守りが一番上の画面かを id で比べていない: $open")
    }

    @Test
    fun `NavHostはログイン中だけのViewModelStoreOwnerの下に置き、ログアウトで画面のViewModelを捨てる`() {
        val body = navHostBody()
        val provider = "CompositionLocalProvider(LocalViewModelStoreOwner provides rememberViewModelStoreOwner())"
        val navHost = "NavHost(navController = navController"

        val providerAt = body.indexOf(provider)
        val navHostAt = body.indexOf(navHost)
        assertTrue(providerAt >= 0, "ログイン中だけの ViewModelStoreOwner を置いていない（ログアウトしても画面の ViewModel が残る）")
        assertTrue(navHostAt >= 0, "SignedInNavHost に NavHost が無い")
        assertTrue(providerAt < navHostAt, "ViewModelStoreOwner を NavHost より後に置いている")
        assertTrue(navHost in blockAfter(body, provider), "NavHost がログイン中だけの ViewModelStoreOwner の下に無い")
    }

    @Test
    fun `投稿詳細は、見えなくなった時と合成から外れた時の両方で曲を止める`() {
        // 曲 PR 8：別の画面へ進むと、詳細は合成から外れた後に ON_STOP になることがあり、ON_STOP だけの見張りでは受け取れない。
        // 止まった時と外れた時の両方で止める形（onStopOrDispose）を、配線のソースで固定する（ViewModel の止め方は単体試験で見ている）。
        // 回転・ダークモードの切り替え（構成の変更）では止めない（iOS は回しても止まらない）。改行・字下げの違いは見ない
        val detail = blockAfter(navHostBody(), "composable<PostDetailRoute>")
        val flat = detail.replace(Regex("""\s+"""), " ")
        assertTrue("val activity = LocalActivity.current" in flat, "投稿詳細が、構成の変更かを知るための Activity を読んでいない")
        assertTrue(
            "LifecycleStartEffect(viewModel) { onStopOrDispose { if (activity?.isChangingConfigurations != true) viewModel.stopMusic() } }" in flat,
            "投稿詳細に、見えなくなった時と外れた時に曲を止める配線（構成の変更のときは止めない）が無い",
        )
        assertTrue("LifecycleEventEffect(" !in detail, "投稿詳細が ON_STOP だけを見る形に戻っている")
    }
}
