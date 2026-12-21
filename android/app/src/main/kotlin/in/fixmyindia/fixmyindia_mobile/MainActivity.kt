package `in`.fixmyindia.fixmyindia_mobile

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val keyboardMediaChannel = "in.fixmyindia/keyboard_media"
    private val maxKeyboardMediaBytes = 10 * 1024 * 1024

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, keyboardMediaChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "readContentUri") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uriValue = call.argument<String>("uri")
                if (uriValue.isNullOrBlank()) {
                    result.error("invalid_uri", "A content URI is required.", null)
                    return@setMethodCallHandler
                }
                val uri = Uri.parse(uriValue)
                if (uri.scheme != "content") {
                    result.error("invalid_uri", "Only Android content URIs are supported.", null)
                    return@setMethodCallHandler
                }
                try {
                    val input = contentResolver.openInputStream(uri)
                    if (input == null) {
                        result.error("unreadable_uri", "Android could not open this media.", null)
                        return@setMethodCallHandler
                    }
                    input.use { stream ->
                        val output = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            total += count
                            if (total > maxKeyboardMediaBytes) {
                                result.error("media_too_large", "Keyboard media exceeds 10 MB.", null)
                                return@setMethodCallHandler
                            }
                            output.write(buffer, 0, count)
                        }
                        result.success(output.toByteArray())
                    }
                } catch (error: SecurityException) {
                    result.error("permission_denied", "Android did not grant access to this keyboard media.", null)
                } catch (error: Exception) {
                    result.error("read_failed", error.message ?: "Could not read keyboard media.", null)
                }
            }
    }
}
