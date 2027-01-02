// ⭐️ 気分の額縁を本番向けで出すかの設定が、ビルドに正しく焼き込まれているかの検査（気分フレーム）
package com.yoshidometoru.soramoyou

import java.io.File
import java.util.Properties
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 単体テストは本番向けの変種（prodDebug）で走る。作業ディレクトリはモジュール直下（android/app）。 */
class MoodFrameBuildSettingTest {

    @Test
    fun `BuildConfigに焼き込んだ値は、gradle_propertiesの設定と同じ`() {
        val properties = Properties().apply { File("../gradle.properties").reader(Charsets.UTF_8).use { load(it) } }
        assertEquals(properties.getProperty("soramoyou.moodFrame"), BuildConfig.MOOD_FRAME_ENABLED.toString())
    }

    @Test
    fun `本番向けでも出す`() {
        // 本番の投稿に mood・frameId・frameCaption を書く（2027-01-02 利用者の OK で false から true にした）。
        // 値を変えるときは利用者の OK を取り、このテストも一緒に書き換える
        assertTrue(BuildConfig.MOOD_FRAME_ENABLED)
    }

    @Test
    fun `文書の保存の部品には、焼き込んだ設定をそのまま渡す`() {
        // ここに true を直に書いても、ほかの試験はどれも緑のままで、本番向けの守りだけが外れるため、書き方を固定する
        val container = File("src/main/kotlin/com/yoshidometoru/soramoyou/di/AppContainer.kt").readText()
        val passed = Regex("moodFrameEnabled\\s*=\\s*(\\S+?),?\\s").findAll(container).map { it.groupValues[1] }.toList()
        assertEquals(listOf("com.yoshidometoru.soramoyou.BuildConfig.MOOD_FRAME_ENABLED"), passed)
    }

    @Test
    fun `検証用の変種はいつも出し、書き込みの段階とは別の設定にする`() {
        val script = File("build.gradle.kts").readText()
        val emulator = script.substringAfter("create(\"emulator\")").substringBefore("\n        }")
        assertTrue("buildConfigField(\"boolean\", \"MOOD_FRAME_ENABLED\", \"true\")" in emulator)
        assertEquals(2, Regex("\"MOOD_FRAME_ENABLED\"").findAll(script).count(), "焼き込む所は、本番向けの既定と検証用の 2 つだけ")
    }
}
