package io.github.anikwon.emotune.diary

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 일기 내보내기·백업 파일을 휴대폰의 기본 "다운로드(Download)" 폴더에 저장하는 채널.
 *
 * Dart 쪽: lib/download_saver.dart
 *
 * - Android 10(API 29) 이상: MediaStore.Downloads에 등록해서 저장 (저장소 권한 불필요)
 * - Android 9 이하: 저장소 쓰기 권한을 요청한 뒤 Download 폴더에 직접 저장
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "emotune/downloads"
        private const val REQUEST_WRITE_STORAGE = 4201
    }

    // Android 9 이하에서 권한 응답을 기다리는 동안 보관하는 작업
    private var pendingSave: (() -> Unit)? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveToDownloads") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val fileName = call.argument<String>("fileName")
                val mimeType = call.argument<String>("mimeType")
                val bytes = call.argument<ByteArray>("bytes")
                if (fileName == null || mimeType == null || bytes == null) {
                    result.error("bad_args", "fileName, mimeType, bytes가 필요합니다", null)
                    return@setMethodCallHandler
                }

                val save = { save(fileName, mimeType, bytes, result) }

                // Android 6~9: 실행 중 권한 요청이 필요 (Android 5 이하는 설치 시 허용됨)
                val needsPermission = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                    checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                    PackageManager.PERMISSION_GRANTED

                if (needsPermission) {
                    pendingSave = save
                    pendingResult = result
                    requestPermissions(
                        arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                        REQUEST_WRITE_STORAGE,
                    )
                } else {
                    save()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_WRITE_STORAGE) return

        val save = pendingSave
        val result = pendingResult
        pendingSave = null
        pendingResult = null

        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            save?.invoke()
        } else {
            result?.error("permission_denied", "저장소 권한이 거부되어 저장하지 못했습니다", null)
        }
    }

    /** 저장 후 성공하면 "Download/파일이름" 형태의 표시용 경로를 돌려줌 */
    private fun save(fileName: String, mimeType: String, bytes: ByteArray, result: MethodChannel.Result) {
        try {
            val savedName = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveWithMediaStore(fileName, mimeType, bytes)
            } else {
                saveLegacy(fileName, mimeType, bytes)
            }
            result.success("${Environment.DIRECTORY_DOWNLOADS}/$savedName")
        } catch (e: Exception) {
            result.error("save_failed", e.message ?: e.toString(), null)
        }
    }

    /** Android 10 이상: MediaStore에 등록. 같은 이름이 있으면 시스템이 "이름 (1)"처럼 바꿔 줌 */
    private fun saveWithMediaStore(fileName: String, mimeType: String, bytes: ByteArray): String {
        val resolver = contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, mimeType)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            // 쓰는 도중에는 다른 앱에 보이지 않도록 '작성 중' 표시
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("다운로드 폴더에 파일을 만들지 못했습니다")

        try {
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("파일을 열지 못했습니다")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null) // 실패하면 빈 파일을 남기지 않음
            throw e
        }

        // 실제로 저장된 이름 (중복 시 바뀌었을 수 있음)
        resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) return it.getString(0)
        }
        return fileName
    }

    /** Android 9 이하: Download 폴더에 직접 저장 후 미디어 스캔(파일 앱에 바로 보이도록) */
    @Suppress("DEPRECATION")
    private fun saveLegacy(fileName: String, mimeType: String, bytes: ByteArray): String {
        val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        dir.mkdirs()

        // 같은 이름이 있으면 "이름 (1).확장자" 형태로 피함
        var file = File(dir, fileName)
        var n = 1
        while (file.exists()) {
            val dot = fileName.lastIndexOf('.')
            val base = if (dot > 0) fileName.substring(0, dot) else fileName
            val ext = if (dot > 0) fileName.substring(dot) else ""
            file = File(dir, "$base ($n)$ext")
            n++
        }
        file.writeBytes(bytes)
        MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf(mimeType), null)
        return file.name
    }
}
