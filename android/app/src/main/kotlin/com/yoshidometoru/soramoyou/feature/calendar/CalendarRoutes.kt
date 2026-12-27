// ⭐️ 空カレンダーの行き先（型安全ルート）（組1）
package com.yoshidometoru.soramoyou.feature.calendar

import kotlinx.serialization.Serializable

/** 自分の空カレンダー（iOS: Views/SkyCalendarDiaryView.swift の本人用）。日ごとの一覧は、行き先を増やさずこの画面の中で出す。 */
@Serializable
data object SkyCalendarRoute
