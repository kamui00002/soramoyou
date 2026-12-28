// ⭐️ ホームの「すべて／あなた向け」の差し込み口（組4 の土台。中身はあなた向けの PR が書く）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.runtime.Composable
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.feed.HomeFeedFrame
import com.yoshidometoru.soramoyou.feature.feed.PostBookmark

/**
 * ホームの題の下を包み、切り替えを足す口。null なら今の「すべて」だけを出す。まだ中身が無いので、いつも null。
 *
 * @param bookmark カードに出す 🔖（「すべて」と同じ物）。知らせ（notice）はホームが出すので、ここでは呼ばない。
 */
@Composable
internal fun forYouHomeFrame(container: AppContainer, bookmark: PostBookmark?, onOpenPost: (PostId) -> Unit): HomeFeedFrame? = null
