import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services") apply false
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use(keystoreProperties::load)
}

fun propOrEnv(propKey: String, envKey: String): String? {
    val propValue = keystoreProperties.getProperty(propKey)?.trim()
    if (!propValue.isNullOrEmpty()) return propValue
    val envValue = System.getenv(envKey)?.trim()
    if (!envValue.isNullOrEmpty()) return envValue
    return null
}

val releaseStoreFilePath = propOrEnv("storeFile", "ANDROID_KEYSTORE_PATH")
val releaseStorePassword = propOrEnv("storePassword", "ANDROID_KEYSTORE_PASSWORD")
val releaseKeyAlias = propOrEnv("keyAlias", "ANDROID_KEY_ALIAS")
val releaseKeyPassword = propOrEnv("keyPassword", "ANDROID_KEY_PASSWORD")

val hasReleaseSigning =
    !releaseStoreFilePath.isNullOrBlank() &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

val releaseTaskRequested = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true) || it.contains("bundle", ignoreCase = true)
}

val googleServicesJsonFile = project.file("google-services.json")
val googleServicesJsonText = if (googleServicesJsonFile.exists()) {
    googleServicesJsonFile.readText()
} else {
    ""
}

data class FlavorConfig(
    val applicationId: String,
    val appLabel: String,
    val deepLinkScheme: String,
    val applicationClass: String = "com.maslaki.user.MainApplication",
)

val flavorConfigs =
    mapOf(
        "user" to FlavorConfig("com.maslaki.user", "مسلكي", "maslaki-user"),
        "delivery" to FlavorConfig("com.maslaki.delivery", "مسلكي دلفري", "maslaki-delivery"),
        "captain" to FlavorConfig("com.maslaki.captain", "مسلكي كابتن", "maslaki-captain"),
        "store" to FlavorConfig("com.maslaki.store", "متجر مسلكي", "maslaki-store"),
        "company" to FlavorConfig("com.maslaki.company", "شركات مسلكي", "maslaki-company"),
        "pharmacy" to FlavorConfig("com.maslaki.pharmacy", "صيدلية مسلكي", "maslaki-pharmacy"),
    )

fun requestedFlavorName(): String {
    val explicit =
        (project.findProperty("APP_FLAVOR") as String?)
            ?.trim()
            ?.lowercase()
            ?.takeIf { it in flavorConfigs.keys }
    if (explicit != null) return explicit

    val taskNames = gradle.startParameter.taskNames.map { it.lowercase() }
    for (flavor in flavorConfigs.keys) {
        if (taskNames.any { task -> task.contains(flavor) }) {
            return flavor
        }
    }
    return "user"
}

val requestedFlavorConfig = flavorConfigs.getValue(requestedFlavorName())
val hasConfiguredFirebaseClient =
    googleServicesJsonText.contains("\"package_name\": \"${requestedFlavorConfig.applicationId}\"")

if (hasConfiguredFirebaseClient) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.lifecycle(
        "Skipping Google Services plugin for applicationId=${requestedFlavorConfig.applicationId}; no matching client in google-services.json.",
    )
}

android {
    // Root mobile surface is the user app only.
    namespace = "com.maslaki.user"
    compileSdk = maxOf(flutter.compileSdkVersion, 36)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Keep Android 7 support; Sentry Flutter 9.x remains compatible with API 24.
        minSdk = flutter.minSdkVersion
        targetSdk = maxOf(flutter.targetSdkVersion, 36)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Custom Application: native decline of incoming calls while the app is closed.
        manifestPlaceholders["applicationName"] = "com.maslaki.user.MainApplication"
        manifestPlaceholders["appLabel"] = flavorConfigs.getValue("user").appLabel
        manifestPlaceholders["deepLinkScheme"] = flavorConfigs.getValue("user").deepLinkScheme
    }

    flavorDimensions += "app"

    productFlavors {
        flavorConfigs.forEach { (name, config) ->
            create(name) {
                dimension = "app"
                applicationId = config.applicationId
                manifestPlaceholders["appLabel"] = config.appLabel
                manifestPlaceholders["deepLinkScheme"] = config.deepLinkScheme
                manifestPlaceholders["applicationName"] =
                    if (name == "store") "android.app.Application" else config.applicationClass
            }
        }
    }

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = file(releaseStoreFilePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        // Flutter's profile build (AOT, debug-signed) for on-device performance checks.
        maybeCreate("profile").apply {
            manifestPlaceholders["usesCleartextTraffic"] = "false"
            signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            manifestPlaceholders["usesCleartextTraffic"] = "true"
        }
        release {
            manifestPlaceholders["usesCleartextTraffic"] = "false"
            // R8 full mode + optimized resource shrinking. Plugin artifacts provide
            // their consumer rules; app rules pin plugin, Pigeon and JNI entry points.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                // Keep local non-release workflows running, but block real release packaging.
                signingConfig = signingConfigs.getByName("debug")
                if (releaseTaskRequested) {
                    throw GradleException(
                        "Release signing is not configured. Create android/key.properties " +
                            "or set env vars: ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, " +
                            "ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD.",
                    )
                }
                logger.warn(
                    "Release signing not configured yet. Debug key is used only for non-release tasks.",
                )
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.12.4")
    implementation("androidx.core:core:1.17.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}

// Flutter 3.47 can add the dev-only integration_test plugin to the generated
// Android registrant while correctly excluding its Android library from a
// release classpath. Remove only that generated registration before release
// Java compilation; debug/integration-test builds keep the plugin unchanged.
val sanitizeReleasePluginRegistrant = tasks.register("sanitizeReleasePluginRegistrant") {
    doLast {
        val registrant =
            file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java")
        if (!registrant.exists()) return@doLast

        val source = registrant.readText()
        val integrationTestRegistration = Regex(
            """(?s)\n\s*try\s*\{\s*flutterEngine\.getPlugins\(\)\.add\(new dev\.flutter\.plugins\.integration_test\.IntegrationTestPlugin\(\)\);\s*\}\s*catch\s*\(Exception e\)\s*\{\s*Log\.e\(TAG,\s*"Error registering plugin integration_test,[^"]*",\s*e\);\s*\}""",
        )
        val sanitized = source.replace(integrationTestRegistration, "")
        if (sanitized.contains("dev.flutter.plugins.integration_test.IntegrationTestPlugin")) {
            throw GradleException(
                "Unable to remove dev-only integration_test registration from release build.",
            )
        }
        if (sanitized != source) registrant.writeText(sanitized)
    }
}

tasks.matching {
    name.startsWith("compileFlutterBuild") && name.endsWith("Release")
}.configureEach {
    val flutterReleaseTask = this
    sanitizeReleasePluginRegistrant.configure {
        mustRunAfter(flutterReleaseTask)
    }
}

tasks.withType<org.gradle.api.tasks.compile.JavaCompile>().configureEach {
    if (name.contains("Release")) {
        dependsOn(sanitizeReleasePluginRegistrant)
    }
}
