package com.nasirulislam.halal_hisab

import android.Manifest
import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * The app's only screen. Besides the Flutter UI it handles:
 *
 * * Google Drive sign-in for the backup feature (Google Identity Services, "drive.file"
 *   scope: the app can only see files it created itself).
 * * App lock: unlocking with the fingerprint / face or the phone's own screen lock.
 * * "Use from PC": starting and stopping [PcService], which keeps the app running while
 *   the PC connection is on, even after this screen is closed.
 *
 * The Flutter engine is kept in [FlutterEngineCache] and is not destroyed with this
 * screen, so the small PC server inside it keeps running after the app is closed (while
 * [PcService] keeps the process alive).
 */
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var unlockPending: MethodChannel.Result? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        return cache.get(ENGINE_ID) ?: FlutterEngine(context.applicationContext).also { cache.put(ENGINE_ID, it) }
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "authorize" -> authorize(call.argument<Boolean>("interactive") ?: false, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canUnlock" -> result.success(keyguard().isDeviceSecure)
                "unlock" -> unlock(call.argument<String>("title") ?: "", call.argument<String>("cancel") ?: "Cancel", result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PcService.CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    askNotificationPermission()
                    PcService.start(applicationContext, call.argument<String>("text") ?: "", call.argument<String>("action") ?: "Disconnect")
                    result.success(null)
                }
                "stop" -> {
                    PcService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Android 13+: the "Use from PC is on" notification needs this permission. */
    private fun askNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4713)
        }
    }

    private fun keyguard() = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager

    /** Fingerprint / face, or the phone's PIN / pattern / password. */
    private fun unlock(title: String, cancel: String, result: MethodChannel.Result) {
        if (!keyguard().isDeviceSecure) {
            result.success("unavailable")
            return
        }
        if (unlockPending != null) {
            result.success("busy")
            return
        }
        if (Build.VERSION.SDK_INT >= 30) {
            val prompt = BiometricPrompt.Builder(this)
                .setTitle(title)
                .setAllowedAuthenticators(
                    android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
                .build()
            runPrompt(prompt, result)
        } else if (Build.VERSION.SDK_INT >= 29) {
            @Suppress("DEPRECATION")
            val prompt = BiometricPrompt.Builder(this).setTitle(title).setDeviceCredentialAllowed(true).build()
            runPrompt(prompt, result)
        } else {
            // Older phones: the phone's own lock screen check.
            @Suppress("DEPRECATION")
            val intent = keyguard().createConfirmDeviceCredentialIntent(title, null)
            if (intent == null) {
                result.success("unavailable")
                return
            }
            unlockPending = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, UNLOCK_CODE)
        }
    }

    @TargetApi(29)
    private fun runPrompt(prompt: BiometricPrompt, result: MethodChannel.Result) {
        unlockPending = result
        prompt.authenticate(CancellationSignal(), mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult?) = finishUnlock("ok")
            override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = finishUnlock("canceled")
        })
    }

    private fun finishUnlock(status: String) {
        val r = unlockPending ?: return
        unlockPending = null
        r.success(status)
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
        if (requestCode == UNLOCK_CODE) {
            finishUnlock(if (resultCode == Activity.RESULT_OK) "ok" else "canceled")
            return
        }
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
        private const val LOCK_CHANNEL = "halal_hisab/lock"
        private const val UNLOCK_CODE = 4712
        const val ENGINE_ID = "main"
        private const val REQUEST_CODE = 4711
        private const val DRIVE_FILE_SCOPE = "https://www.googleapis.com/auth/drive.file"
    }
}
