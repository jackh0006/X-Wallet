package com.jackh0006.xwallet

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.jackh0006.xwallet/files"
    private val maxImportBytes = 8 * 1024 * 1024
    private var pendingSave: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingOpen: MethodChannel.Result? = null
    private var pendingScan: MethodChannel.Result? = null

    private val scanLauncher =
        registerForActivityResult(ScanContract()) { result ->
            val pending = pendingScan
            pendingScan = null
            if (pending == null) return@registerForActivityResult
            pending.success(result.contents?.trim().orEmpty())
        }

    private val cameraPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val pending = pendingScan
            if (granted) {
                launchScanner()
            } else {
                pendingScan = null
                pending?.error(
                    "camera_permission",
                    "Camera permission is required to scan a wallet QR. Enable it in Android settings and try again.",
                    null,
                )
            }
        }

    private fun launchScanner() {
        val options = ScanOptions()
            .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            .setPrompt("Scan a wallet QR — decoded on this device")
            .setBeepEnabled(false)
            .setOrientationLocked(false)
            .setBarcodeImageEnabled(false)
        scanLauncher.launch(options)
    }

    private val createDocument =
        registerForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri: Uri? ->
            val result = pendingSave
            val bytes = pendingSaveBytes
            pendingSave = null
            pendingSaveBytes = null
            if (result == null) return@registerForActivityResult
            if (uri == null) {
                result.success(false)
                return@registerForActivityResult
            }
            try {
                contentResolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes ?: ByteArray(0))
                    stream.flush()
                } ?: throw IllegalStateException("Cannot open the selected file.")
                result.success(true)
            } catch (error: Exception) {
                result.error("write_failed", error.message, null)
            }
        }

    private val openDocument =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
            val result = pendingOpen
            pendingOpen = null
            if (result == null) return@registerForActivityResult
            if (uri == null) {
                result.success(null)
                return@registerForActivityResult
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                    val out = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val read = stream.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > maxImportBytes) {
                            throw IllegalArgumentException("Selected file is larger than 8 MiB.")
                        }
                        out.write(buffer, 0, read)
                    }
                    out.toByteArray()
                } ?: throw IllegalStateException("Cannot open the selected file.")
                result.success(bytes)
            } catch (error: Exception) {
                result.error("read_failed", error.message, null)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // FLAG_SECURE blocks screenshots and screen recording of wallet
        // secrets, recovery phrases and QR codes.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        // Reject touches that the system marks as obscured by an overlay.
        // This is a defense against tapjacking/overlay attacks.
        window.decorView.filterTouchesWhenObscured = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveBytes" -> {
                        if (pendingSave != null) {
                            result.error("busy", "A save dialog is already open.", null)
                            return@setMethodCallHandler
                        }
                        val name = call.argument<String>("name") ?: "x-wallet-file"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("bad_args", "Missing file bytes.", null)
                            return@setMethodCallHandler
                        }
                        pendingSave = result
                        pendingSaveBytes = bytes
                        createDocument.launch(name)
                    }
                    "openBytes" -> {
                        if (pendingOpen != null) {
                            result.error("busy", "A file dialog is already open.", null)
                            return@setMethodCallHandler
                        }
                        pendingOpen = result
                        openDocument.launch(arrayOf("*/*"))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.jackh0006.xwallet/qr",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> {
                    if (pendingScan != null) {
                        result.error("busy", "A camera scan is already open.", null)
                        return@setMethodCallHandler
                    }
                    pendingScan = result
                    if (ContextCompat.checkSelfPermission(
                            this@MainActivity,
                            Manifest.permission.CAMERA,
                        ) == PackageManager.PERMISSION_GRANTED
                    ) {
                        launchScanner()
                    } else {
                        cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
