import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firebase AI Logic API provider: `-PaiBackend=vertexAI` or `aiBackend=vertexAI` in gradle.properties.
// Anything other than exactly "googleAI" or "vertexAI" falls back to "googleAI".
val aiBackend: String = (project.findProperty("aiBackend") as String?)
    ?.takeIf { it == "googleAI" || it == "vertexAI" }
    ?: "googleAI"

// Release signing: android/key.properties (gitignored) points at the upload keystore.
val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyPropertiesFile.inputStream().use { stream -> keyProperties.load(stream) }
}
val hasReleaseKeystore = keyPropertiesFile.exists()

android {
    namespace = "com.pulsenav.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.pulsenav.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        buildConfigField("String", "AI_BACKEND", "\"$aiBackend\"")
    }

    buildFeatures {
        buildConfig = true
    }

    // Lets JVM tests construct PulseNavBridge (Handler/Looper stubs return defaults instead of throwing).
    testOptions {
        unitTests.isReturnDefaultValues = true
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("key.properties not found: signing the release build with the DEBUG key. This APK must not be distributed.")
                signingConfigs.getByName("debug")
            }
        }
    }
}

// Flutter's `profile` build type does not inherit the `release` source set or its dependencies.
// Reuse the release AppCheckFactoryProvider (Play Integrity) so profile builds contain no debug provider.
android.sourceSets.maybeCreate("profile").java.srcDir("src/release/kotlin")

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}


dependencies {
    implementation("androidx.activity:activity:1.9.3")

    // Firebase: the BoM matches the version used by the FlutterFire plugins (firebase_core 5.2.0).
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    // Firebase AI Logic hybrid inference (versions pinned by the spec, not managed by the BoM).
    implementation("com.google.firebase:firebase-ai:18.2.0")
    implementation("com.google.firebase:firebase-ai-ondevice:16.0.0-beta08")
    // App Check: debug provider only in debug builds, Play Integrity everywhere else.
    debugImplementation("com.google.firebase:firebase-appcheck-debug")
    releaseImplementation("com.google.firebase:firebase-appcheck-playintegrity")
    add("profileImplementation", "com.google.firebase:firebase-appcheck-playintegrity")

    // Camera, hand tracking and OCR.
    val cameraX = "1.7.0"
    implementation("androidx.camera:camera-core:$cameraX")
    implementation("androidx.camera:camera-camera2:$cameraX")
    implementation("androidx.camera:camera-lifecycle:$cameraX")
    implementation("androidx.lifecycle:lifecycle-process:2.8.7")
    implementation("com.google.mediapipe:tasks-vision:1.2.3")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")

    // JVM unit tests: Kotest property testing.
    testImplementation("io.kotest:kotest-property:6.2.7")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    testImplementation("io.kotest:kotest-runner-junit5:6.2.7")
}

// Kotest runs on JUnit Platform.
tasks.withType<Test>().configureEach {
    useJUnitPlatform()
}

// MergedManifestPolicyTest reads the merged manifests of both build types, so the merge tasks run first.
tasks.withType<Test>().configureEach {
    dependsOn("processDebugMainManifest", "processReleaseMainManifest")
    for (variant in listOf("debug", "release")) {
        val cap = variant.replaceFirstChar { it.uppercase() }
        val manifest = layout.buildDirectory
            .file("intermediates/merged_manifest/$variant/process${cap}MainManifest/AndroidManifest.xml")
        systemProperty("pulsenav.mergedManifest.$variant", manifest.get().asFile.absolutePath)
    }
}

// Copies the shared Morse parity vectors (generated by the Dart tests) into the JVM test resources.
// Skipped until the golden file exists.
val copyMorseParityGolden by tasks.registering(Copy::class) {
    val golden = file("../../test/golden/morse_parity.json")
    onlyIf { golden.exists() }
    from(golden)
    into(layout.projectDirectory.dir("src/test/resources"))
}
tasks.withType<Test>().configureEach { dependsOn(copyMorseParityGolden) }
