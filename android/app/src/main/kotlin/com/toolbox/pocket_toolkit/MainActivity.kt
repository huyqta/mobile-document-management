package com.toolbox.pocket_toolkit

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// local_auth cần FragmentActivity để hiện hộp thoại sinh trắc học.
class MainActivity : FlutterFragmentActivity() {
    private val clipboard by lazy { getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocket_toolkit/clipboard")
            .setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> result.success(read())
                "changeToken" -> result.success(changeToken())
                "write" -> {
                    write(call.argument<String>("text")!!, call.argument<Boolean>("sensitive") == true)
                    result.success(null)
                }
                "clear" -> {
                    clear()
                    result.success(null)
                }
                "setSecure" -> {
                    val flag = WindowManager.LayoutParams.FLAG_SECURE
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("clipboard", e.message, null)
        }
    }

    private fun read(): Map<String, Any?>? {
        val clip = clipboard.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        return mapOf(
            "text" to clip.getItemAt(0).coerceToText(this)?.toString(),
            "sensitive" to isSensitive(clip.description),
        )
    }

    // Chỉ đọc mô tả, không đọc nội dung, nên Android 12+ không hiện thông báo
    // "đã dán từ bảng nhớ tạm".
    private fun changeToken(): String? = clipboard.primaryClipDescription?.timestamp?.toString()

    private fun isSensitive(d: ClipDescription): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && d.extras?.getBoolean(EXTRA_SENSITIVE) == true

    private fun write(text: String, sensitive: Boolean) {
        val clip = ClipData.newPlainText("text", text)
        if (sensitive) {
            // Android 13+ dùng cờ này để che nội dung trong bản xem trước.
            clip.description.extras = PersistableBundle().apply { putBoolean(EXTRA_SENSITIVE, true) }
        }
        clipboard.setPrimaryClip(clip)
    }

    private fun clear() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            clipboard.clearPrimaryClip()
        } else {
            clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
        }
    }

    private companion object {
        // ClipDescription.EXTRA_IS_SENSITIVE chỉ có từ API 33, nhưng Google
        // khuyến nghị dùng thẳng chuỗi này cho các bản cũ hơn.
        const val EXTRA_SENSITIVE = "android.content.extra.IS_SENSITIVE"
    }
}
