// ⭐️ 選ばれていない間に組み立てた一覧が、選ばれたら続きを 1 回読むことを、端末で確かめる（android-for-you 要件 5.1・10.9）
package com.yoshidometoru.soramoyou.feature.foryou

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.data.model.PostImageView
import com.yoshidometoru.soramoyou.data.model.PostView
import com.yoshidometoru.soramoyou.feature.feed.FeedBody
import com.yoshidometoru.soramoyou.feature.feed.FeedUiState
import com.yoshidometoru.soramoyou.feature.feed.LikeDisplay
import com.yoshidometoru.soramoyou.ui.theme.SoramoyouTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Firebase は使わない。末尾がすぐ見える 1 件だけの一覧で確かめる。 */
@RunWith(AndroidJUnit4::class)
class FeedBodyActiveDeviceTest {

    @get:Rule
    val rule = createComposeRule()

    private var active by mutableStateOf(false)
    private var loadMoreCount = 0

    /** 写真の URL は読み込めない形（通信しない）。 */
    private val post = PostView(
        postId = PostId("p"),
        userId = Uid("alice"),
        images = listOf(PostImageView(url = "", thumbnail = null, width = null, height = null, order = 0)),
        caption = null,
        hashtags = null,
        visibility = null,
        likesCount = 0,
        createdAt = null,
        capturedAt = null,
        timeOfDay = null,
        skyType = null,
    )

    @Test
    fun readsNextPageOnceAfterBecomingActive() {
        rule.setContent {
            SoramoyouTheme {
                FeedBody(
                    state = FeedUiState(posts = listOf(post)),
                    authors = emptyMap(),
                    isOnline = true,
                    likes = LikeDisplay(liked = emptySet(), countOverrides = emptyMap(), canLike = false),
                    onRefresh = {},
                    onLoadMore = { loadMoreCount++ },
                    onToggleLike = {},
                    onOpenPost = {},
                    moderationMenu = {},
                    topCards = emptyList(),
                    bookmark = null,
                    active = active,
                )
            }
        }
        rule.runOnIdle { assertEquals("選ばれていない間は読まない", 0, loadMoreCount) }

        active = true
        rule.runOnIdle { assertEquals("選ばれたら 1 回読む", 1, loadMoreCount) }
    }
}
