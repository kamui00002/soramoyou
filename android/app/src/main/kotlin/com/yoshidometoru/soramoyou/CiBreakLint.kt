package com.yoshidometoru.soramoyou

import android.os.Build

/** CI の壊す試験。minSdk より新しい API を守りなしで呼び、lint の NewApi のエラーを作る。確かめたら消す。 */
internal fun ciBreakLint(): Int = Build.getMajorSdkVersion(Build.VERSION.SDK_INT_FULL)
