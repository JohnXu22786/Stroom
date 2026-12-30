plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream
import java.util.Base64

// The Android CI smoke test runs on an x86_64 emulator. Keep release builds
// arm64-only, while allowing CI to select the emulator ABI explicitly.
val ciAndroidAbi = System.getenv("STROOM_CI_ANDROID_ABI")
val releaseBuildRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}
val flutterNodeDefine = providers.gradleProperty("dart-defines").orNull
    ?.split(',')
    ?.mapNotNull { encoded ->
        runCatching { String(Base64.getDecoder().decode(encoded)) }.getOrNull()
    }
    ?.firstOrNull { it.startsWith("STROOM_NODE_MOBILE=") }
    ?.substringAfter('=')
val nodeMobileSetting = providers.gradleProperty("stroomNodeMobile").orNull
    ?: providers.environmentVariable("STROOM_NODE_MOBILE").orNull
    ?: flutterNodeDefine
val nodeMobileEnabled = nodeMobileSetting?.let {
    it.equals("true", ignoreCase = true) || it == "1"
} ?: releaseBuildRequested

val keystoreProps = Properties()
val keystorePropsFile = rootProject.file("key.properties")
if (keystorePropsFile.exists()) {
    keystoreProps.load(FileInputStream(keystorePropsFile))
}

fun prop(key: String, env: String): String {
    val envValue = System.getenv(env)
    if (envValue != null && envValue.isNotEmpty()) return envValue
    val v = keystoreProps.getProperty(key)
    if (v != null && v.isNotEmpty()) return v
    return ""
}

android {
    namespace = "com.johntsui.stroom"
    compileSdk = 36
    ndkVersion = if (nodeMobileEnabled) "29.0.14206865" else "28.2.13676358"

    buildFeatures {
        buildConfig = true
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.johntsui.stroom"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"

        if (nodeMobileEnabled) {
            externalNativeBuild {
                cmake {
                    arguments += listOf("-DANDROID_STL=c++_shared")
                }
            }
        }

        buildConfigField("boolean", "STROOM_NODE_MOBILE", nodeMobileEnabled.toString())

        ndk {
            abiFilters.clear()
            abiFilters.add(ciAndroidAbi?.takeIf { it == "x86_64" } ?: "arm64-v8a")
        }
    }

    if (nodeMobileEnabled) {
        externalNativeBuild {
            cmake {
                path = file("src/main/cpp/CMakeLists.txt")
                version = "3.22.1"
            }
        }
        sourceSets.getByName("main").assets.srcDir("build/generated/node-mobile-assets")
    }

    signingConfigs {
        create("release") {
            val sf = prop("storeFile", "KEYSTORE_PATH")
            if (sf.isNotEmpty() && file(sf).exists()) {
                storeFile = file(sf)
                storePassword = prop("storePassword", "KEYSTORE_PASSWORD")
                keyAlias = prop("keyAlias", "KEY_ALIAS")
                keyPassword = prop("keyPassword", "KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            lint {
                checkReleaseBuilds = false
                abortOnError = false
            }
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )

            val hasStore = signingConfigs.getByName("release").storeFile != null
            if (hasStore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation("org.jetbrains.kotlin:kotlin-stdlib:2.1.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // SAF (Storage Access Framework) 支持
    implementation("androidx.documentfile:documentfile:1.0.1") {
        because("DocumentFile.fromTreeUri() for SAF access")
    }
    // Activity Result API (registerForActivityResult) — force high version
    implementation("androidx.activity:activity:1.9.3") {
        because("ComponentActivity.registerForActivityResult()")
    }
    implementation("androidx.activity:activity-ktx:1.9.3") {
        because("Kotlin extensions for Activity Result API")
    }
}

configurations.all {
    resolutionStrategy {
        force("androidx.activity:activity:1.9.3")
        force("androidx.activity:activity-ktx:1.9.3")
    }
}

flutter {
    source = "../.."
}
