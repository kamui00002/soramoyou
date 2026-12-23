// ⭐️ 「色で探す」の 8 色（組1。ギャラリーと検索で共有する。iOS: Views/SearchView.swift:363-372 の ColorSelectionButton.presets）
package com.yoshidometoru.soramoyou.ui.theme

import androidx.annotation.StringRes
import androidx.compose.ui.graphics.Color
import com.yoshidometoru.soramoyou.R

/**
 * 「色で探す」の 1 色。
 *
 * @property nameRes 色の名前（丸の下に出し、TalkBack にも読ませる）。
 * @property hex 問い合わせに渡す文字。投稿の `skyColors` と完全一致で比べるので、iOS と 1 文字も変えない。
 * @property color 丸の色。画面の側では色の値を作れない（ScreenStyleSourceTest）ので、ここに持つ。
 */
data class SkyColorPreset(@param:StringRes val nameRes: Int, val hex: String, val color: Color)

/** iOS と同じ 8 色を、iOS と同じ並びで。 */
val SkyColorPresets: List<SkyColorPreset> = listOf(
    SkyColorPreset(R.string.color_preset_blue, "#0000FF", Color(0xFF0000FF)),
    SkyColorPreset(R.string.color_preset_red, "#FF0000", Color(0xFFFF0000)),
    SkyColorPreset(R.string.color_preset_green, "#00FF00", Color(0xFF00FF00)),
    SkyColorPreset(R.string.color_preset_yellow, "#FFFF00", Color(0xFFFFFF00)),
    SkyColorPreset(R.string.color_preset_purple, "#800080", Color(0xFF800080)),
    SkyColorPreset(R.string.color_preset_orange, "#FFA500", Color(0xFFFFA500)),
    SkyColorPreset(R.string.color_preset_pink, "#FFC0CB", Color(0xFFFFC0CB)),
    SkyColorPreset(R.string.color_preset_cyan, "#00FFFF", Color(0xFF00FFFF)),
)
