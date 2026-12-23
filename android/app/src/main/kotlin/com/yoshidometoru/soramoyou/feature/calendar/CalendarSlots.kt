// ⭐️ ホームとプロフィールに差し込む、カレンダーの仲間の部品（連続日数・過去の今日・空カレンダーの入口）の口（組1。中身は組2）
package com.yoshidometoru.soramoyou.feature.calendar

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.di.AppContainer

/*
 * どれも「いま出すもの」を返す。出すものが無ければ null を返し、置く側は場所も作らない（空の項目を一覧に足すと、読み上げの件数が変わる）。
 * 読み込みはこの関数の中で行う（ホーム・プロフィールの 1 枚が出ている間ずっと合成に入っているので、出すものが無くても動く）。
 * 返す中身が受け取る Modifier は、置く側のカードの面（ガラス）。ガラスの部品はこのファイルから参照できないので
 * （ScreenStyleSourceTest）、カードの根にそのまま付ける。
 */

/**
 * ホームの一番上の「◯日連続」（iOS: Views/Components/SkyStreakChipView.swift）。続いているときだけ返す。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenCalendar 押したとき。iOS は空図鑑を開くが、Android に図鑑は無いので空カレンダーを開く。
 */
@Composable
internal fun streakHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenCalendar: () -> Unit,
): (@Composable (Modifier) -> Unit)? = null

/**
 * ホームの「◯年前の今日の空」（iOS: Views/OnThisDayCardView.swift）。同じ月日の過去の投稿があるときだけ返す。
 *
 * @param refreshCount ホームを引っ張って更新した回数。増えたら読み直す。
 * @param onOpenPost 押したとき。その投稿の詳細を開く。
 */
@Composable
internal fun onThisDayHomeCard(
    container: AppContainer,
    refreshCount: Int,
    onOpenPost: (PostId) -> Unit,
): (@Composable (Modifier) -> Unit)? = null

/** 自分のプロフィールの「空カレンダーを見る」（iOS: Views/ProfileView.swift:439-459）。見出しのカードの下に置く。 */
@Composable
internal fun skyCalendarProfileEntry(onOpenCalendar: () -> Unit): (@Composable (Modifier) -> Unit)? = null
