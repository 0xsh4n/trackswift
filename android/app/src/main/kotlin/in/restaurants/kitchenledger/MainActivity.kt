package `in`.restaurants.kitchenledger

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.Executors
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import android.util.Base64

class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kitchenledger/storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "directory") result.success(filesDir.absolutePath)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kitchenledger/pin")
            .setMethodCallHandler { call, result ->
                if (call.method != "create" && call.method != "verify") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val pin = call.argument<String>("pin")
                val record = call.argument<String>("record")
                if (pin == null || !pin.matches(Regex("[0-9]{6,12}"))) {
                    result.error("invalid", "Invalid PIN", null)
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        if (call.method == "create") {
                            val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
                            val hash = derive(pin, salt)
                            val encoded = "v1:" + Base64.encodeToString(salt, Base64.NO_WRAP) + ":" +
                                Base64.encodeToString(hash, Base64.NO_WRAP)
                            runOnUiThread { result.success(encoded) }
                        } else {
                            val parts = record?.split(":") ?: emptyList()
                            val valid = if (parts.size == 3 && parts[0] == "v1") {
                                val salt = Base64.decode(parts[1], Base64.NO_WRAP)
                                val expected = Base64.decode(parts[2], Base64.NO_WRAP)
                                salt.size == 16 && expected.size == 32 &&
                                    MessageDigest.isEqual(derive(pin, salt), expected)
                            } else false
                            runOnUiThread { result.success(valid) }
                        }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("security", "PIN service unavailable", null) }
                    }
                }
            }
    }

    private fun derive(pin: String, salt: ByteArray): ByteArray {
        val spec = PBEKeySpec(pin.toCharArray(), salt, 600000, 256)
        return try {
            SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
