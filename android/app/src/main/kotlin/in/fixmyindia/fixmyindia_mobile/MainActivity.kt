package `in`.fixmyindia.fixmyindia_mobile

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val keyboardMediaChannel = "in.fixmyindia/keyboard_media"
    private val maxKeyboardMediaBytes = 10 * 1024 * 1024
    private val keyboardMediaExecutor = Executors.newSingleThreadExecutor()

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

                // Content providers can be slow. Never read user-selected media on
                // Android's main thread, and always return the channel result there.
                keyboardMediaExecutor.execute {
                    try {
                        val bytes = readKeyboardMedia(uri)
                        runOnUiThread { result.success(bytes) }
                    } catch (error: SecurityException) {
                        runOnUiThread {
                            result.error(
                                "permission_denied",
                                "Android did not grant access to this keyboard media.",
                                null
                            )
                        }
                    } catch (error: IllegalArgumentException) {
                        runOnUiThread {
                            result.error("unreadable_uri", error.message, null)
                        }
                    } catch (error: Exception) {
                        runOnUiThread {
                            result.error(
                                "read_failed",
                                "Could not read keyboard media.",
                                null
                            )
                        }
                    }
                }
            }
    }

    private fun readKeyboardMedia(uri: Uri): ByteArray {
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalArgumentException("Android could not open this media.")

        input.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            var total = 0
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                total += count
                if (total > maxKeyboardMediaBytes) {
                    throw IllegalArgumentException("Keyboard media exceeds 10 MB.")
                }
                output.write(buffer, 0, count)
            }
            return output.toByteArray()
        }
    }

    override fun onDestroy() {
        keyboardMediaExecutor.shutdown()
        super.onDestroy()
    }
}
