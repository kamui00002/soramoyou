// ⭐️ 投稿の 🔖 と、ホームの一覧を包む口の型（組4 の土台）
package com.yoshidometoru.soramoyou.feature.feed

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.data.model.PostView

/**
 * カードと詳細に出す 🔖。
 *
 * @property button 投稿 1 件の 🔖 のボタン。いいねの隣に置く。
 * @property notice 画面に 1 つだけ置く、失敗の知らせ。呼ぶのは画面のファイル（FeedScreen・TagDetailScreen・PostDetailScreen）だけ。
 */
class PostBookmark(val button: @Composable (PostView) -> Unit, val notice: @Composable () -> Unit)

/** ホームの題の下を包む口。受け取るのは今の「すべて」の中身。 */
typealias HomeFeedFrame = @Composable (allFeed: @Composable (Modifier) -> Unit) -> Unit
