package com.app.gneissai

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    /** The PDF to copy once the user has picked a place for it. */
    private var pdfPath: String? = null
    private var pdfResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android may close the app while its file picker is open.
        pdfPath = pdfPath ?: savedInstanceState?.getString(PDF_PATH)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(PDF_PATH, pdfPath)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.app.gneissai/files")
            .setMethodCallHandler { call, result ->
                if (call.method == "savePdf") {
                    savePdf(call.arguments as String, result)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun savePdf(path: String, result: MethodChannel.Result) {
        if (pdfResult != null) {
            result.error("busy", "Another PDF is being saved.", null)
            return
        }
        val request = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/pdf")
            .putExtra(Intent.EXTRA_TITLE, File(path).name)
        try {
            startActivityForResult(request, SAVE_PDF)
            pdfPath = path
            pdfResult = result
        } catch (error: ActivityNotFoundException) {
            result.error("unavailable", "This phone has no app for saving files.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE_PDF) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val path = pdfPath
        val result = pdfResult
        pdfPath = null
        pdfResult = null
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null || path == null) {
            result?.success(false)
            return
        }
        try {
            val output = contentResolver.openOutputStream(target) ?: throw IOException("No access.")
            output.use { File(path).inputStream().use { input -> input.copyTo(it) } }
            result?.success(true)
        } catch (error: IOException) {
            result?.error("failed", error.message, null)
        }
    }

    private companion object {
        const val SAVE_PDF = 4201
        const val PDF_PATH = "pdfPath"
    }
}
