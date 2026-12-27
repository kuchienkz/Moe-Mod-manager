package mwp.kuchienkz.m3remote

import android.Manifest.permission.CAMERA
import android.content.pm.PackageManager.PERMISSION_GRANTED
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Asks for the camera when the app wants to scan (`lib/platform/camera.dart`).
 * The scanner would ask by itself, but again after each "Don't allow".
 */
class MainActivity : FlutterActivity() {
    private var waiting: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moe/camera")
            .setMethodCallHandler { call, result ->
                when {
                    call.method != "ask" -> result.notImplemented()
                    checkSelfPermission(CAMERA) == PERMISSION_GRANTED ->
                        result.success(true)
                    else -> {
                        waiting?.success(false)
                        waiting = result
                        requestPermissions(arrayOf(CAMERA), ASK_CAMERA)
                    }
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK_CAMERA) return
        waiting?.success(grantResults.firstOrNull() == PERMISSION_GRANTED)
        waiting = null
    }

    private companion object {
        const val ASK_CAMERA = 4701
    }
}
