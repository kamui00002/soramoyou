// ⭐️ コメントの絵（android-comments 要件 5.1）
package com.yoshidometoru.soramoyou.feature.comments

import androidx.compose.ui.graphics.vector.ImageVector
import com.yoshidometoru.soramoyou.ui.component.pathIcon

/** ふきだし。Material Icons の ChatBubbleOutline と同じ形。 */
internal val CommentIcon: ImageVector = pathIcon(
    "Comment",
    "M20,2H4C2.9,2 2,2.9 2,4v18l4,-4h14c1.1,0 2,-0.9 2,-2V4C22,2.9 21.1,2 20,2zM20,16H5.17L4,17.17V4h16V16z",
)
