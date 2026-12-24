// ⭐️ iOS 版の手順で模様の画像を計算して得た黄金値（Kiro android-sky-analysis タスク 1.2・要件 8.3・8.4）
package com.yoshidometoru.soramoyou.data.image

/**
 * iOS 版の縮小・区画の平均・式を Mac の CoreImage で動かして得た値。**手で直さない**（合わせるために期待値を変えない）。
 *
 * - 元のソース：Services/SkyTypeClassifier.swift と Services/ImageService.swift（最後に変わったコミット 0ba4570c4d0eef4f24c3c08832d3ec0340d9708d）
 * - iPhone の上で動かした値ではない。CoreImage は CPU で描いた。作る道具は手元だけに置く
 * - 模様は [WIDTH]×[HEIGHT]。[Pattern.bands] が空なら左半分が黒・右半分が白。帯は上から並び、帯の中は上の色から下の色へ
 *   `(上 × (n − i) + 下 × i) / n`（i＝帯の中の行、n＝帯の行数 − 1、整数の割り算）で変わる
 */
internal object SkyImageGolden {
    const val WIDTH = 1280
    const val HEIGHT = 960

    /** 横の帯。[bottom]＝下端の行（含まない）、[from]・[to]＝上端と下端の色（0xRRGGBB） */
    class Band(val bottom: Int, val from: Int, val to: Int)

    /**
     * @param cells 全体を 5×5 に分けた平均の色（左の列から、列の中は下から上へ）
     * @param mean 全体の平均の色
     * @param types 時間帯が 無し・朝・昼・夕方・夜 のときの空の種類。色の並びで答えが揺れるものは `-`（比べない）
     */
    class Pattern(val name: String, val bands: List<Band>, val cells: String, val mean: String, val kelvin: Int, val types: String)

    val PATTERNS: List<Pattern> = listOf(
        Pattern(
            "half", listOf(),
            "#000000 #000000 #000000 #000000 #000000 #000000 #000000 #000000 #000000 #000000 #BCBCBC #BCBCBC #BCBCBC " +
                "#BCBCBC #BCBCBC #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF #FFFFFF",
            "#BCBCBC", 6504, "cloudy cloudy cloudy cloudy cloudy",
        ),
        Pattern(
            "gradient", listOf(Band(960, 0x1E5AB4, 0xF0C8A0)),
            "#DBBDA1 #B1A7A5 #8791A9 #5D7BAD #3465B1 #DBBDA1 #B1A7A5 #8791A9 #5D7BAD #3465B1 #DBBDA1 #B1A7A5 #8791A9 " +
                "#5D7BAD #3465B1 #DBBDA1 #B1A7A5 #8791A9 #5D7BAD #3465B1 #DBBDA1 #B1A7A5 #8791A9 #5D7BAD #3465B1",
            "#9695AA", 8228, "clear clear clear clear clear",
        ),
        Pattern(
            "clear", listOf(Band(640, 0x2F6FD0, 0x8FC0F0), Band(960, 0x304020, 0x182010)),
            "#1F2914 #597992 #77ABE7 #5A93DE #3D7BD4 #1F2914 #597992 #77ABE7 #5A93DE #3D7BD4 #1F2914 #597992 #77ABE7 " +
                "#5A93DE #3D7BD4 #1F2914 #597992 #77ABE7 #5A93DE #3D7BD4 #1F2914 #597992 #77ABE7 #5A93DE #3D7BD4",
            "#5482BB", 10000, "clear clear clear clear clear",
        ),
        Pattern(
            "cloudy", listOf(Band(640, 0x9A9EA4, 0xC8CACC), Band(960, 0x505848, 0x303828)),
            "#394131 #848784 #BCBFC1 #AEB1B5 #A0A4A9 #394131 #848783 #BCBEC1 #AEB1B5 #A0A4A9 #394131 #848784 #BCBFC1 " +
                "#AEB1B5 #A0A4A9 #394131 #848783 #BCBEC1 #AEB1B5 #A0A4A9 #394131 #848784 #BCBFC1 #AEB1B5 #A0A4A9",
            "#979B9C", 6785, "cloudy cloudy cloudy cloudy cloudy",
        ),
        Pattern(
            "sunset", listOf(Band(640, 0xB04828, 0xF8A040), Band(960, 0x201008, 0x080404)),
            "#0F0705 #965E24 #E68A3A #D06F32 #BA552B #0F0705 #965E24 #E68A3A #D06F32 #BA552B #0F0705 #965E24 #E68A3A " +
                "#D06F32 #BA552B #0F0705 #965E24 #E68A3A #D06F32 #BA552B #0F0705 #965E24 #E68A3A #D06F32 #BA552B",
            "#B2632A", 2109, "sunset sunset sunset sunset sunset",
        ),
        Pattern(
            "sunrise", listOf(Band(640, 0xC890D8, 0xF8B0B8), Band(960, 0x403848, 0x201828)),
            "#292131 #9B6F7A #ECA7BF #DD9EC9 #CF94D3 #292131 #9B6F7A #EBA7BF #DD9EC9 #CF94D3 #292131 #9B6F7A #ECA7BF " +
                "#DD9EC9 #CF94D3 #292131 #9B6F7A #EBA7BF #DD9EC9 #CF94D3 #292131 #9B6F7A #ECA7BF #DD9EC9 #CF94D3",
            "#BD87A9", 5215, "sunrise sunrise sunrise sunset sunrise",
        ),
        Pattern(
            "storm", listOf(Band(640, 0x181818, 0x484848), Band(960, 0x101010, 0x080808)),
            "#0A0A0A #292929 #3C3C3C #2D2D2D #1F1F1F #0A0A0A #292929 #3C3C3C #2D2D2D #1F1F1F #0A0A0A #292929 #3C3C3C " +
                "#2D2D2D #1F1F1F #0A0A0A #292929 #3C3C3C #2D2D2D #1F1F1F #0A0A0A #292929 #3C3C3C #2D2D2D #1F1F1F",
            "#292929", 6504, "storm storm storm storm storm",
        ),
    )
}
