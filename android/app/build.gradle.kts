import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.nasirulislam.halal_hisab"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.nasirulislam.halal_hisab"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Every build (GitHub and PC) is signed with the same key, so a new version
    // installs over the old one and the data on the phone stays.
    // Google Drive backup is also tied to this key (its SHA-1 is registered in Google Cloud).
    // The key is never stored in this repository.
    //
    // Where the key comes from:
    // 1. GitHub Actions: the workflow writes the key from the ANDROID_KEYSTORE_* repository
    //    secrets to a temporary file and passes it in HH_KEYSTORE_* variables.
    // 2. A build on your own computer: android/key.properties (git-ignored) with
    //    storeFile, storePassword, keyAlias, keyPassword.
    // 3. No key at all (for example a pull request from someone else's copy of the
    //    repository): Android's debug key, so the build still works but is not an update.
    val keyProps = Properties()
    val keyPropsFile = rootProject.file("key.properties")
    if (keyPropsFile.exists()) keyPropsFile.inputStream().use { stream -> keyProps.load(stream) }
    fun setting(env: String, prop: String): String? =
        System.getenv(env)?.takeIf { it.isNotBlank() } ?: keyProps.getProperty(prop)?.takeIf { it.isNotBlank() }
    val keyPath = setting("HH_KEYSTORE_PATH", "storeFile")
    val keyFile = keyPath?.let { rootProject.file(it) }
    val haveKey = keyFile != null && keyFile.exists()
    signingConfigs {
        if (haveKey) {
            create("shared") {
                storeFile = keyFile
                storePassword = setting("HH_KEYSTORE_PASSWORD", "storePassword")
                keyAlias = setting("HH_KEY_ALIAS", "keyAlias")
                keyPassword = setting("HH_KEY_PASSWORD", "keyPassword")
            }
        }
    }

    buildTypes {
        val signing = if (haveKey) signingConfigs.getByName("shared") else signingConfigs.getByName("debug")
        release {
            signingConfig = signing
        }
        debug {
            signingConfig = signing
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Google sign-in for Drive backup (Google Identity Services authorization)
    implementation("com.google.android.gms:play-services-auth:21.3.0")
}
