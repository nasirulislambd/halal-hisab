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
    // The key lives only in this private repository. Never make the repository public.
    // Google Drive backup is also tied to this key (its SHA-1 is registered in Google Cloud).
    signingConfigs {
        create("shared") {
            storeFile = file("halal_hisab_shared.jks")
            storePassword = "***REMOVED***"
            keyAlias = "***REMOVED***"
            keyPassword = "***REMOVED***"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("shared")
        }
        debug {
            signingConfig = signingConfigs.getByName("shared")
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
