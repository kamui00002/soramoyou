// ⭐️ 投稿にまとう気分と、写真に付ける額縁の形（気分フレーム）
package com.yoshidometoru.soramoyou.contract.model

/**
 * 気分（5 種）。額縁の色を決める。[raw] は Firestore の `mood` にそのまま書く文字列、[displayName] は画面に出す日本語である。
 * どちらも iOS 版の `Mood` と 1 文字も違わない（違うと、片方の OS で書いた値をもう片方が読み違える）。
 *
 * 出典（読んだ現物）：Soramoyou/Soramoyou/Models/Mood.swift の `enum Mood`（文字列値・並び順・`displayName`）。
 * アイコンと色は描画用の値なので、ここへ持ち込まない（色は `:app` の ui/theme）。
 */
enum class Mood(val raw: String, val displayName: String) {
    CALM("calm", "穏やか"),
    UPLIFTED("uplifted", "高揚"),
    WISTFUL("wistful", "切ない"),
    DIGNIFIED("dignified", "凛"),
    DREAMY("dreamy", "夢幻");

    companion object {
        /** 文字列値から気分を引く。完全一致だけ（[SkyType.fromRaw] と同じ）。未知の文字列・`null` は `null`。 */
        fun fromRaw(raw: String?): Mood? = entries.firstOrNull { it.raw == raw }
    }
}

/**
 * 額縁の形（3 種）。[raw] は `frameId`（`{気分}_{形}`）の後ろ半分に使う文字列。
 * 出典：同じファイルの `enum FrameStyle`。
 */
enum class FrameStyle(val raw: String, val displayName: String) {
    /** 気分の色の縁と、写真を囲む白い線。 */
    CLASSIC("classic", "クラシック"),

    /** 白い余白と、写真を囲む気分の色の線。 */
    MATTE("matte", "マット"),

    /** 写真の下だけの帯。 */
    BOTTOM_BAND("bottomBand", "バンド");

    companion object {
        /** 文字列値から形を引く。完全一致だけ。未知の文字列・`null` は `null`。 */
        fun fromRaw(raw: String?): FrameStyle? = entries.firstOrNull { it.raw == raw }
    }
}
