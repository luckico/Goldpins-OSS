import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.luckico.goldpins"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.luckico.goldpins"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Minimum Android 11 (API 30).
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The engine exists for 64-bit ABIs only (NativeAOT has no 32-bit Android target), so ship no
    // 32-bit code: such devices then cannot install an app that could not open saves.
    packaging {
        jniLibs {
            excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**")
        }
    }

    androidResources {
        noCompress += listOf("gz")
    }

    val keyProps = Properties().apply {
        val f = rootProject.file("key.properties")
        if (f.isFile) f.inputStream().use(::load)
    }
    fun signOpt(envName: String, propName: String): String? =
        System.getenv(envName)?.takeIf { it.isNotBlank() }
            ?: keyProps.getProperty(propName)?.takeIf { it.isNotBlank() }

    val releaseStoreFile = signOpt("GP_ANDROID_STORE_FILE", "storeFile")
    val releaseStorePassword = signOpt("GP_ANDROID_STORE_PASSWORD", "storePassword")
    val releaseKeyAlias = signOpt("GP_ANDROID_KEY_ALIAS", "keyAlias")
    val releaseKeyPassword = signOpt("GP_ANDROID_KEY_PASSWORD", "keyPassword")
    val releaseSigningParts = listOf(
        releaseStoreFile,
        releaseStorePassword,
        releaseKeyAlias,
        releaseKeyPassword,
    )
    val hasReleaseSigning = releaseSigningParts.all { it != null }
    check(hasReleaseSigning || releaseSigningParts.all { it == null }) {
        "Incomplete Android release signing config: set all four of " +
            "GP_ANDROID_STORE_FILE, GP_ANDROID_STORE_PASSWORD, " +
            "GP_ANDROID_KEY_ALIAS, GP_ANDROID_KEY_PASSWORD (or android/key.properties)."
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                val rawPath = releaseStoreFile!!
                val expandedPath = if (rawPath.startsWith("~/")) {
                    System.getProperty("user.home") + rawPath.substring(1)
                } else {
                    rawPath
                }
                val f = file(expandedPath)
                check(f.isFile) { "Android keystore not found: ${f.path}" }
                storeFile = f
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    // Play Store App Bundles must never be signed with the debug key.
    tasks.matching { it.name == "bundleRelease" }.configureEach {
        doFirst {
            check(hasReleaseSigning) {
                "bundleRelease requires release signing " +
                    "(GP_ANDROID_* env vars or android/key.properties)."
            }
        }
    }

    val isDirectRelease = (project.findProperty("directRelease") as? String)?.equals("true", ignoreCase = true) == true
    if (isDirectRelease) {
        // Attach to `release` sourceSet so AGP merges src/direct/AndroidManifest.xml
        // ON TOP OF src/main/AndroidManifest.xml rather than replacing it.
        sourceSets.getByName("release") {
            manifest.srcFile("src/direct/AndroidManifest.xml")
            res.srcDir("src/direct/res")
        }
    }

    buildTypes {
        release {
            // Uses release signing when GP_ANDROID_* env vars or key.properties are present;
            // falls back to debug keys for local/open-source APK builds.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
