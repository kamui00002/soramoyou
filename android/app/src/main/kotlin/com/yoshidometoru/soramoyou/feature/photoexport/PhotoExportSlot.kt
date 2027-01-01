// ⭐️ 投稿詳細の「写真に保存」「共有」の差し込み口：メニューの項目・進み具合・ダイアログ・共有の画面を開く（android-photo-save-share）
package com.yoshidometoru.soramoyou.feature.photoexport

import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.detail.PostDetailUiState
import com.yoshidometoru.soramoyou.feature.detail.PostPhotoExportSlot
import com.yoshidometoru.soramoyou.feature.root.mainScope
import com.yoshidometoru.soramoyou.ui.theme.DesignTokens
import java.io.File

/**
 * 投稿詳細に差し込む、写真の保存と共有。自分の投稿でも他人の投稿でも出す（2027-01-01 の利用者の決定）。
 *
 * @param detail 投稿詳細の状態。表示できた投稿の写真だけを対象にする。
 */
@Composable
internal fun photoExportSlot(container: AppContainer, detail: PostDetailUiState): PostPhotoExportSlot {
    val viewModel: PhotoExportViewModel = viewModel(
        factory = viewModelFactory {
            initializer { PhotoExportViewModel(container.photoExporter, container.networkMonitor.isOnline, mainScope()) }
        },
    )
    val photos = (detail as? PostDetailUiState.Loaded)?.post?.images?.map { it.url }.orEmpty()
    LaunchedEffect(viewModel, photos) { viewModel.onPhotos(photos) }

    // 別の画面へ進んだ・裏に回ったら止める。画面の回転などの作り直しでは止めない（曲と同じ。SoramoyouApp.kt の stopMusic の説明）
    val activity = LocalActivity.current
    LifecycleStartEffect(viewModel) {
        onStopOrDispose { if (activity?.isChangingConfigurations != true) viewModel.stop() }
    }

    val state by viewModel.state.collectAsStateWithLifecycle()
    val isOnline by viewModel.isOnline.collectAsStateWithLifecycle()

    val context = LocalContext.current
    LaunchedEffect(viewModel, state.shareFile) {
        state.shareFile?.let { file ->
            // 開く前に下げる（開いている間の作り直しで、もう一度開かないように）
            viewModel.onShareOpened()
            context.startActivity(Intent.createChooser(shareIntent(context, file), null))
        }
    }

    val menuItems: @Composable (() -> Unit) -> Unit = { closeMenu ->
        PhotoExportMenuItems(
            canSave = viewModel.canSave,
            isOnline = isOnline,
            busy = state.busy,
            onSave = {
                closeMenu()
                viewModel.requestSave()
            },
            onShare = {
                closeMenu()
                viewModel.share()
            },
        )
    }
    return PostPhotoExportSlot(
        menuItems = menuItems.takeIf { state.shownPhoto != null },
        progress = { PhotoExportProgress(state.work) },
        overlay = {
            if (state.choosing != null) {
                SaveChoiceDialog(onThis = viewModel::saveChosen, onAll = viewModel::saveAll, onCancel = viewModel::cancelChoice)
            }
            state.notice?.let { PhotoExportNoticeDialog(it, onDismiss = viewModel::dismissNotice) }
        },
        onPhotoShown = viewModel::onPhotoShown,
    )
}

/**
 * [file] の写真 1 枚だけを渡す共有の中身。文やリンクは付けない（iOS 版と同じ）。
 * 読む許しは、渡した相手にこの 1 枚の分だけ出る（FileProvider。ほかのファイルの場所は res/xml/shared_photo_paths.xml で閉じている）。
 */
private fun shareIntent(context: Context, file: File): Intent {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}$SHARED_PHOTOS_AUTHORITY_SUFFIX", file)
    return Intent(Intent.ACTION_SEND).apply {
        type = "image/jpeg"
        putExtra(Intent.EXTRA_STREAM, uri)
        // 共有の画面に写真の小さな絵を出すのと、読む許しを渡すのに要る
        clipData = ClipData.newRawUri(null, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}

/** マニフェストの FileProvider の authorities の、アプリ ID より後ろ。 */
internal const val SHARED_PHOTOS_AUTHORITY_SUFFIX = ".sharedphotos"

@Composable
private fun PhotoExportMenuItems(canSave: Boolean, isOnline: Boolean, busy: Boolean, onSave: () -> Unit, onShare: () -> Unit) {
    val enabled = isOnline && !busy
    if (canSave) {
        DropdownMenuItem(text = { Text(stringResource(R.string.action_save_photo)) }, onClick = onSave, enabled = enabled)
    }
    DropdownMenuItem(text = { Text(stringResource(R.string.action_share_photo)) }, onClick = onShare, enabled = enabled)
    if (!isOnline) {
        Text(
            text = stringResource(if (canSave) R.string.photo_export_offline else R.string.photo_share_offline),
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(horizontal = DesignTokens.Spacing.md, vertical = DesignTokens.Spacing.sm),
        )
    }
}

@Composable
private fun PhotoExportProgress(work: PhotoExportWork?) {
    val text = when (work) {
        PhotoExportWork.SAVING -> R.string.photo_saving
        PhotoExportWork.SHARING -> R.string.photo_share_preparing
        null -> return
    }
    Text(
        text = stringResource(text),
        style = MaterialTheme.typography.bodySmall,
        modifier = Modifier
            .padding(horizontal = DesignTokens.Spacing.lg)
            .semantics { liveRegion = LiveRegionMode.Polite },
    )
}

/** 2 枚以上の投稿で、保存する写真を選ぶ。文字を大きくしても全部に届くよう、縦に送れるようにする（通報の理由の選択と同じ形）。 */
@Composable
private fun SaveChoiceDialog(onThis: () -> Unit, onAll: () -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text(stringResource(R.string.photo_save_choice_title)) },
        text = {
            Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                TextButton(onClick = onThis, modifier = Modifier.fillMaxWidth()) {
                    Text(stringResource(R.string.action_save_this_photo), modifier = Modifier.fillMaxWidth())
                }
                TextButton(onClick = onAll, modifier = Modifier.fillMaxWidth()) {
                    Text(stringResource(R.string.action_save_all_photos), modifier = Modifier.fillMaxWidth())
                }
            }
        },
        confirmButton = { TextButton(onClick = onCancel) { Text(stringResource(R.string.action_cancel)) } },
    )
}

@Composable
private fun PhotoExportNoticeDialog(notice: PhotoExportNotice, onDismiss: () -> Unit) {
    val title = photoExportTitle(notice)
    val reason: (@Composable () -> Unit)? = photoExportReason(notice)?.let { id -> @Composable { Text(stringResource(id)) } }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(title.id, *title.args.toTypedArray())) },
        text = reason,
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.action_ok)) } },
    )
}
