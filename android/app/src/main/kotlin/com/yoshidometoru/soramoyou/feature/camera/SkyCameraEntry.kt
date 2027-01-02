// ⭐️ 空カメラの入口：背面のカメラの有無・許可・画面の出し入れ（android-sky-camera 条件 1〜4）
package com.yoshidometoru.soramoyou.feature.camera

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.SensorManager
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.content.ContextCompat
import androidx.core.content.getSystemService
import androidx.core.net.toUri
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.yoshidometoru.soramoyou.R
import com.yoshidometoru.soramoyou.data.camera.CapturedPhoto
import com.yoshidometoru.soramoyou.data.photoexport.MediaStorePhotoAlbum
import com.yoshidometoru.soramoyou.data.photoexport.photoAlbumFor
import com.yoshidometoru.soramoyou.di.AppContainer
import com.yoshidometoru.soramoyou.feature.root.mainScope
import kotlinx.coroutines.Dispatchers

/**
 * 投稿の画面に空カメラを付ける。「撮る」を押したときに呼ぶものを返す。背面のカメラが無い端末では null（「撮る」を出さない）。
 *
 * @param onCaptured 撮った写真を受け取る（投稿の ViewModel の onPhotoCaptured）。
 */
@Composable
internal fun skyCameraEntry(container: AppContainer, onCaptured: (CapturedPhoto) -> Unit): (() -> Unit)? {
    val context = LocalContext.current
    // FEATURE_CAMERA は背面のカメラがあるときだけ立つ（前面だけの端末は FEATURE_CAMERA_ANY と FEATURE_CAMERA_FRONT）
    val hasBackCamera = remember { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA) }
    if (!hasBackCamera) return null

    val viewModel: SkyCameraViewModel = viewModel(
        factory = viewModelFactory { initializer { skyCameraViewModel(container, context.applicationContext) } },
    )
    val state by viewModel.state.collectAsStateWithLifecycle()
    var isDenied by rememberSaveable { mutableStateOf(false) }
    // 続けて 2 回聞くと、2 回目がすぐ「許可なし」で返ってくる
    var isAsking by remember { mutableStateOf(false) }
    val askPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        isAsking = false
        if (granted) {
            isDenied = false
            viewModel.show()
        } else {
            isDenied = true
            viewModel.onPermissionDenied()
        }
    }

    if (state.isShown) SkyCameraScreen(viewModel, state)
    LaunchedEffect(viewModel, state.captured) {
        state.captured?.let {
            onCaptured(it)
            viewModel.onHandedOver()
        }
    }
    if (isDenied) {
        PermissionDeniedDialog(
            onOpenSettings = {
                isDenied = false
                context.openAppSettings()
            },
            onCancel = { isDenied = false },
        )
    }
    return {
        // 設定で許可して戻ってきたときのために、押すたびに見る
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            viewModel.show()
        } else if (!isAsking) {
            isAsking = true
            askPermission.launch(Manifest.permission.CAMERA)
        }
    }
}

private fun skyCameraViewModel(container: AppContainer, context: Context) = SkyCameraViewModel(
    device = CameraXSkyCamera(context),
    tilt = SensorTiltSource(requireNotNull(context.getSystemService<SensorManager>())),
    settingsStore = PreferencesCameraSettingsStore(context.getSharedPreferences("sky_camera", Context.MODE_PRIVATE)),
    folder = container.capturedPhotoFolder,
    album = photoAlbumFor(Build.VERSION.SDK_INT) { MediaStorePhotoAlbum(context.contentResolver, container.reportPhotoFailure) },
    analytics = container.analytics,
    scope = mainScope(),
    io = Dispatchers.IO,
)

@Composable
private fun PermissionDeniedDialog(onOpenSettings: () -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text(stringResource(R.string.camera_denied_title)) },
        text = { Text(stringResource(R.string.camera_denied_message), Modifier.verticalScroll(rememberScrollState())) },
        confirmButton = { TextButton(onClick = onOpenSettings) { Text(stringResource(R.string.camera_open_settings)) } },
        dismissButton = { TextButton(onClick = onCancel) { Text(stringResource(R.string.action_cancel)) } },
    )
}

/** 端末の設定の、このアプリのページ。 */
private fun Context.openAppSettings() =
    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, "package:$packageName".toUri()))
