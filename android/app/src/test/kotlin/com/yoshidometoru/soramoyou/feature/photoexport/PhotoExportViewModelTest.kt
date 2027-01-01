// ⭐️ 投稿詳細の写真の保存と共有の状態の単体テスト（android-photo-save-share 条件 1・2・4・5・6・9・10・11）
package com.yoshidometoru.soramoyou.feature.photoexport

import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.photoexport.PhotoExportFailure
import com.yoshidometoru.soramoyou.data.photoexport.PhotoExporter
import com.yoshidometoru.soramoyou.data.photoexport.PreparedShare
import com.yoshidometoru.soramoyou.feature.immediateScope
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withContext

class PhotoExportViewModelTest {

    private val online = MutableStateFlow(true)
    private val exporter = FakeExporter()
    private val scope = immediateScope()
    private val shared = File("shared.jpg")

    private class FakeExporter(override val canSave: Boolean = true) : PhotoExporter {
        val saves = mutableListOf<Pair<String, CompletableDeferred<PhotoExportFailure?>>>()
        val shares = mutableListOf<Pair<String, CompletableDeferred<PreparedShare>>>()

        // 取り消しに気づかずに終わる処理のまねをする（取り消しの後に知らせが出ないことを、呼ぶ側で守っているかを見る）
        override suspend fun save(url: String): PhotoExportFailure? =
            withContext(NonCancellable) { CompletableDeferred<PhotoExportFailure?>().also { saves += url to it }.await() }

        override suspend fun prepareShare(url: String): PreparedShare =
            withContext(NonCancellable) { CompletableDeferred<PreparedShare>().also { shares += url to it }.await() }
    }

    private fun viewModel(vararg photos: String, exporter: PhotoExporter = this.exporter) =
        PhotoExportViewModel(exporter, online, scope).apply { onPhotos(photos.toList()) }

    private val savedUrls get() = exporter.saves.map { it.first }

    @Test
    fun `1枚の投稿は、選ばせずにすぐ保存し、終わったら知らせる`() {
        val vm = viewModel("a")
        vm.requestSave()
        assertEquals(PhotoExportWork.SAVING, vm.state.value.work)
        assertNull(vm.state.value.choosing)
        exporter.saves.single().second.complete(null)
        assertEquals(PhotoExportNotice.Saved(1), vm.state.value.notice)
        assertNull(vm.state.value.work)
        vm.dismissNotice()
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `2枚以上の投稿は選ばせ、「この画像」は、押したときに見ていた1枚を保存する`() {
        val vm = viewModel("a", "b", "c")
        vm.onPhotoShown(1)
        vm.requestSave()
        assertEquals("b", vm.state.value.choosing)
        assertEquals(emptyList(), savedUrls)
        vm.onPhotoShown(2)
        vm.saveChosen()
        assertEquals(listOf("b"), savedUrls)
        assertNull(vm.state.value.choosing)
    }

    @Test
    fun `「すべて」は順に保存し、途中で失敗しても続けて、保存できた枚数を出す`() {
        val vm = viewModel("a", "b", "c")
        vm.requestSave()
        vm.saveAll()
        exporter.saves[0].second.complete(null)
        exporter.saves[1].second.complete(PhotoExportFailure.LOAD)
        exporter.saves[2].second.complete(null)
        assertEquals(listOf("a", "b", "c"), savedUrls)
        assertEquals(PhotoExportNotice.PartlySaved(2, 3, PhotoExportFailure.LOAD), vm.state.value.notice)
    }

    @Test
    fun `「すべて」が全部できた・1枚もできなかった`() {
        val vm = viewModel("a", "b")
        vm.requestSave()
        vm.saveAll()
        exporter.saves[0].second.complete(null)
        exporter.saves[1].second.complete(null)
        assertEquals(PhotoExportNotice.Saved(2), vm.state.value.notice)

        exporter.saves.clear()
        vm.requestSave()
        vm.saveAll()
        exporter.saves[0].second.complete(PhotoExportFailure.WRITE)
        exporter.saves[1].second.complete(PhotoExportFailure.WRITE)
        assertEquals(PhotoExportNotice.Failed(PhotoExportWork.SAVING, PhotoExportFailure.WRITE), vm.state.value.notice)
    }

    @Test
    fun `選ぶのをやめたら何も保存しない`() {
        val vm = viewModel("a", "b")
        vm.requestSave()
        vm.cancelChoice()
        vm.saveChosen()
        vm.saveAll()
        assertEquals(emptyList(), savedUrls)
    }

    @Test
    fun `共有は、いま見ている1枚を用意し、共有の画面は1回だけ開く`() {
        val vm = viewModel("a", "b")
        vm.onPhotoShown(1)
        vm.share()
        assertEquals(PhotoExportWork.SHARING, vm.state.value.work)
        assertEquals("b", exporter.shares.single().first)
        exporter.shares.single().second.complete(PreparedShare.Ready(shared))
        assertEquals(shared, vm.state.value.shareFile)
        assertNull(vm.state.value.notice)
        // 開く直前に押しても、2 回目は始まらない
        vm.share()
        assertEquals(1, exporter.shares.size)
        vm.onShareOpened()
        assertNull(vm.state.value.shareFile)
    }

    @Test
    fun `共有の用意に失敗したら知らせ、共有の画面は開かない`() {
        val vm = viewModel("a")
        vm.share()
        exporter.shares.single().second.complete(PreparedShare.Failed(PhotoExportFailure.WRITE))
        assertNull(vm.state.value.shareFile)
        assertEquals(PhotoExportNotice.Failed(PhotoExportWork.SHARING, PhotoExportFailure.WRITE), vm.state.value.notice)
    }

    @Test
    fun `途中でもう一度押しても、保存も共有も2回目は始まらない`() {
        val vm = viewModel("a")
        vm.requestSave()
        vm.requestSave()
        vm.share()
        assertEquals(1, exporter.saves.size)
        assertEquals(0, exporter.shares.size)
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `オフラインの間は始めない`() {
        val vm = viewModel("a")
        online.value = false
        vm.requestSave()
        vm.share()
        assertEquals(0, exporter.saves.size + exporter.shares.size)
    }

    @Test
    fun `選んでいる間にオフラインになったら、保存を始めずに理由を出す`() {
        val choices = listOf(PhotoExportViewModel::saveChosen, PhotoExportViewModel::saveAll)
        for (choose in choices) {
            online.value = true
            val vm = viewModel("a", "b")
            vm.requestSave()
            online.value = false
            choose(vm)
            assertNull(vm.state.value.choosing)
            assertNull(vm.state.value.work)
            assertEquals(PhotoExportNotice.Failed(PhotoExportWork.SAVING, PhotoExportFailure.LOAD), vm.state.value.notice)
        }
        assertEquals(0, exporter.saves.size)
    }

    @Test
    fun `途中で止めたら、後から知らせも共有の画面も出さず、残りも保存しない`() {
        val vm = viewModel("a", "b")
        vm.requestSave()
        vm.saveAll()
        vm.stop()
        assertNull(vm.state.value.work)
        exporter.saves.single().second.complete(null)
        assertEquals(listOf("a"), savedUrls)
        assertNull(vm.state.value.notice)

        vm.share()
        vm.stop()
        exporter.shares.single().second.complete(PreparedShare.Ready(shared))
        assertNull(vm.state.value.shareFile)
    }

    @Test
    fun `画面を閉じた・ログアウトした（ViewModelごと捨てた）ときも、後から何も出さない`() {
        val vm = viewModel("a")
        vm.share()
        scope.cancel()
        exporter.shares.single().second.complete(PreparedShare.Ready(shared))
        assertNull(vm.state.value.shareFile)
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `投稿を表示できなくなったら、途中の保存を止め、選ぶダイアログも閉じる`() {
        val vm = viewModel("a", "b")
        vm.requestSave()
        vm.onPhotos(emptyList())
        assertNull(vm.state.value.choosing)
        assertNull(vm.state.value.shownPhoto)

        vm.onPhotos(listOf("a"))
        vm.requestSave()
        vm.onPhotos(emptyList())
        exporter.saves.single().second.complete(null)
        assertNull(vm.state.value.notice)
    }

    @Test
    fun `同じ写真をもう一度渡されても（画面の作り直し）、途中の保存を止めない`() {
        val vm = viewModel("a")
        vm.requestSave()
        vm.onPhotos(listOf("a"))
        assertEquals(PhotoExportWork.SAVING, vm.state.value.work)
    }

    @Test
    fun `読めない写真を見ている間は、保存も共有も出さない`() {
        val vm = viewModel("", "b")
        assertNull(vm.state.value.shownPhoto)
        vm.requestSave()
        vm.share()
        assertEquals(0, exporter.saves.size + exporter.shares.size)
        vm.onPhotoShown(1)
        assertEquals("b", vm.state.value.shownPhoto)
    }

    @Test
    fun `保存を出さない端末では、共有だけを始める`() {
        val shareOnly = FakeExporter(canSave = false)
        val vm = viewModel("a", exporter = shareOnly)
        vm.requestSave()
        assertEquals(0, shareOnly.saves.size)
        vm.share()
        assertEquals(1, shareOnly.shares.size)
    }

    @Test
    fun `知らせの文の出し分け`() {
        val load = PhotoExportFailure.LOAD
        val write = PhotoExportFailure.WRITE
        listOf(
            PhotoExportNotice.Saved(1) to (PhotoExportText(R.string.photo_saved_one) to null),
            PhotoExportNotice.Saved(3) to (PhotoExportText(R.string.photo_saved_many, listOf(3)) to null),
            // 「3枚中2枚を保存しました」の順
            PhotoExportNotice.PartlySaved(2, 3, load) to
                (PhotoExportText(R.string.photo_saved_partly, listOf(3, 2)) to R.string.photo_export_reason_load),
            PhotoExportNotice.Failed(PhotoExportWork.SAVING, write) to
                (PhotoExportText(R.string.photo_save_failed) to R.string.photo_export_reason_write),
            PhotoExportNotice.Failed(PhotoExportWork.SHARING, load) to
                (PhotoExportText(R.string.photo_share_failed) to R.string.photo_export_reason_load),
        ).forEach { (notice, expected) -> assertEquals(expected, photoExportTitle(notice) to photoExportReason(notice)) }
    }
}
