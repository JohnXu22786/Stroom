plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream

// The Android CI smoke test runs on an x86_64 emulator. Keep release builds
// arm64-only, while allowing CI to select the emulator ABI explicitly.
val ciAndroidAbi = System.getenv("STROOM_CI_ANDROID_ABI")
val releaseBuildRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}
val repositoryRoot = rootProject.projectDir.parentFile
val buildConfigScript = repositoryRoot.resolve("tools/mobile-runtime/node_mobile_build_config.py")
val nodeMobileEnabled = providers.exec {
    commandLine(
        "python3",
        buildConfigScript.absolutePath,
        "--configuration",
        if (releaseBuildRequested) "Release" else "Debug",
        "--dart-defines",
        providers.gradleProperty("dart-defines").orNull.orEmpty(),
        "--environment",
        providers.environmentVariable("STROOM_NODE_MOBILE").orNull.orEmpty(),
        "--gradle-property",
        providers.gradleProperty("stroomNodeMobile").orNull.orEmpty(),
    )
}.standardOutput.asText.map { it.trim().toBooleanStrict() }.get()

val nodeMobileStageTask = if (nodeMobileEnabled) {
    tasks.register<Exec>("stageNodeMobileRuntime") {
        val requestedAbi = ciAndroidAbi?.takeIf { it in setOf("arm64-v8a", "x86_64") }
            ?: "arm64-v8a"
        workingDir(repositoryRoot)
        commandLine(
            "python3",
            repositoryRoot.resolve("tools/mobile-runtime/stage_node_mobile.py").absolutePath,
            "android",
            "--android-abis",
            requestedAbi,
        )
    }
} else {
    null
}
val nodeMobileCleanupTask = if (!nodeMobileEnabled) {
    tasks.register("removeNodeMobileGeneratedBundle") {
        doLast {
            repositoryRoot.resolve("assets/mobile-node/packages.bundle.cjs").delete()
        }
    }
} else {
    null
}
val nodeMobilePreparationTask = nodeMobileStageTask ?: nodeMobileCleanupTask

tasks.configureEach {
    val needsMobileRuntime = name == "preBuild" ||
        name.startsWith("externalNativeBuild") ||
        name.startsWith("configureCMake") ||
        name.startsWith("buildCMake") ||
        (name.startsWith("merge") && name.endsWith("Assets")) ||
        name.startsWith("compileFlutterBuild")
    if (nodeMobilePreparationTask != null && needsMobileRuntime) {
        dependsOn(nodeMobilePreparationTask)
    }
}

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
