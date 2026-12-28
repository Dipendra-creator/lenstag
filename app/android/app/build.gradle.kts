plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.lenstag.lenstag"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.lenstag.lenstag"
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

    androidResources {
        noCompress += "tflite" // the models are read straight from the APK
    }

    // LensTag's own key, when the build is given one (GitHub Actions: see .github/workflows/android-apk.yml). Android
    // only installs an update over an app signed with the same key.
    val keyFile = System.getenv("LENSTAG_KEYSTORE")?.takeIf { it.isNotEmpty() }
    if (keyFile != null) {
        signingConfigs.create("lenstag") {
            storeFile = file(keyFile)
            storePassword = System.getenv("LENSTAG_STORE_PASSWORD")
            keyAlias = System.getenv("LENSTAG_KEY_ALIAS")
            keyPassword = System.getenv("LENSTAG_KEY_PASSWORD")
        }
    }

    buildTypes {
        release {
            // Without that key, the debug one, so `flutter run --release` and a fresh checkout still work.
            signingConfig = signingConfigs.getByName(if (keyFile != null) "lenstag" else "debug")
            // Code shrinking is off on purpose. With it on, R8 removed the constructor
            // WorkManager's database (androidx.work.impl.WorkDatabase_Impl) is created with by
            // reflection, so the app crashed the moment it opened (v0.2.0). The libraries here
            // (ML Kit, CameraX, WorkManager, jni) lean on reflection, so a few extra MB of code
            // is the safer trade.
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles("proguard-rules.pro")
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

// The camera and the person finder (CameraEngine.kt, PeopleFinder.kt). CameraX is the version the camera plugin
// brings too, so there is one copy of it.
dependencies {
    val camerax = "1.6.2"
    implementation("androidx.camera:camera-core:$camerax")
    implementation("androidx.camera:camera-camera2:$camerax")
    implementation("androidx.camera:camera-lifecycle:$camerax")
    implementation("org.tensorflow:tensorflow-lite:2.17.0")
}
