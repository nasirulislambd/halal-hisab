package com.nasirulislam.halal_hisab

import android.content.Intent
import android.view.WindowManager
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Google Drive sign-in for the backup feature.
 *
 * Uses Google Identity Services to get a short-lived access token for the
 * "drive.file" scope (the app can only see files it created itself). The Dart
 * side uploads the backup with that token. Nothing here runs unless the user
 * has turned on Google Drive backup.
 */
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "authorize" -> authorize(call.argument<Boolean>("interactive") ?: false, result)
                else -> result.notImplemented()
            }
        }
        // "Use from PC": keep the screen on while the server runs and its screen is open.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "keepOn") {
                if (call.argument<Boolean>("on") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun authorize(interactive: Boolean, result: MethodChannel.Result) {
        val request = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope(DRIVE_FILE_SCOPE)))
            .build()
        Identity.getAuthorizationClient(this).authorize(request)
            .addOnSuccessListener { auth ->
                if (!auth.hasResolution()) {
                    result.success(mapOf("status" to "ok", "token" to auth.accessToken))
                    return@addOnSuccessListener
                }
                if (!interactive) {
                    result.success(mapOf("status" to "needs_consent"))
                    return@addOnSuccessListener
                }
                if (pending != null) {
                    result.success(mapOf("status" to "busy"))
                    return@addOnSuccessListener
                }
                val intent = auth.pendingIntent
                if (intent == null) {
                    result.success(mapOf("status" to "error", "message" to "no consent screen"))
                    return@addOnSuccessListener
                }
                pending = result
                try {
                    startIntentSenderForResult(intent.intentSender, REQUEST_CODE, null, 0, 0, 0, null)
                } catch (e: Exception) {
                    pending = null
                    result.success(mapOf("status" to "error", "message" to e.toString()))
                }
            }
            .addOnFailureListener { e -> result.success(failure(e)) }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CODE) return
        val result = pending ?: return
        pending = null
        // Read the answer even when Android reports "canceled": after an account is
        // picked, a setup problem (for example error 10, the Android client is missing
        // in Google Cloud) also comes back as RESULT_CANCELED, with the real reason inside.
        if (data == null) {
            result.success(mapOf("status" to "canceled", "message" to "no answer from Google (result $resultCode)"))
            return
        }
        try {
            val auth = Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data)
            if (auth.accessToken != null) {
                result.success(mapOf("status" to "ok", "token" to auth.accessToken))
            } else {
                result.success(mapOf("status" to "error", "message" to "Google gave no access token (result $resultCode)"))
            }
        } catch (e: Exception) {
            result.success(failure(e))
        }
    }

    private fun failure(e: Exception): Map<String, Any?> {
        val code = (e as? ApiException)?.statusCode
        // 10 = DEVELOPER_ERROR: the Google Cloud project / Android client is not set up yet.
        val status = when (code) {
            10 -> "not_configured"
            7 -> "offline"
            16, 12501 -> "canceled"
            else -> "error"
        }
        return mapOf("status" to status, "code" to code, "message" to e.toString())
    }

    companion object {
        private const val CHANNEL = "halal_hisab/google_drive"
        private const val SCREEN_CHANNEL = "halal_hisab/screen"
        private const val REQUEST_CODE = 4711
        private const val DRIVE_FILE_SCOPE = "https://www.googleapis.com/auth/drive.file"
    }
}
