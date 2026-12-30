import java.util.Properties

// Clé de signature de version : lue dans android/key.properties (poste local)
// ou dans les variables d'environnement SPOT_* (GitHub Actions).
// Sans clé, l'APK est signé avec la clé de debug, comme avant.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    keyProps.getProperty(prop) ?: System.getenv(env)?.takeIf { it.isNotBlank() }
val releaseStoreFile = signingValue("storeFile", "SPOT_KEYSTORE_PATH")
val releaseStorePassword = signingValue("storePassword", "SPOT_KEYSTORE_PASSWORD")

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ch.francois.carto_meteo_gps"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Requis par ota_update (mises à jour dans l'appli).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ch.francois.carto_meteo_gps"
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

        // « Spot V3 test » (SPOT_V3=true) : autre identifiant, donc installée à
        // côté de Spot, avec son nom et son icône. Voir lib/src/v3.dart.
        val v3 = System.getenv("SPOT_V3") == "true"
        if (v3) applicationIdSuffix = ".v3"
        manifestPlaceholders["spotLabel"] = if (v3) "Spot V3 test" else "Spot"
        manifestPlaceholders["spotIcon"] = if (v3) "@mipmap/ic_spot_v3" else "@mipmap/ic_spot"
    }

    signingConfigs {
        if (releaseStoreFile != null && releaseStorePassword != null) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = releaseStorePassword
                keyAlias = keyProps.getProperty("keyAlias") ?: "spot"
                keyPassword = keyProps.getProperty("keyPassword") ?: releaseStorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
