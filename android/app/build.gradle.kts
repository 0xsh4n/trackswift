import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = rootProject.file("key.properties")
val signingProperties = Properties()
if (signingFile.exists()) signingFile.inputStream().use { signingProperties.load(it) }
val signingEnvironment = listOf(
    "ANDROID_KEYSTORE_PATH", "ANDROID_STORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD"
).associateWith { System.getenv(it) }
val useEnvironmentSigning = signingEnvironment.values.any { it != null }
if (useEnvironmentSigning) {
    require(signingEnvironment.values.all { !it.isNullOrEmpty() }) {
        "Android signing environment is incomplete"
    }
}

android {
    namespace = "in.restaurants.kitchenledger"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        applicationId = "in.restaurants.kitchenledger"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    signingConfigs {
        if (useEnvironmentSigning || signingFile.exists()) {
            create("release") {
                storeFile = rootProject.file(
                    if (useEnvironmentSigning) signingEnvironment.getValue("ANDROID_KEYSTORE_PATH")!!
                    else signingProperties.getProperty("storeFile")
                )
                storePassword = if (useEnvironmentSigning) signingEnvironment["ANDROID_STORE_PASSWORD"] else signingProperties.getProperty("storePassword")
                keyAlias = if (useEnvironmentSigning) signingEnvironment["ANDROID_KEY_ALIAS"] else signingProperties.getProperty("keyAlias")
                keyPassword = if (useEnvironmentSigning) signingEnvironment["ANDROID_KEY_PASSWORD"] else signingProperties.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            isDebuggable = false
            isMinifyEnabled = true
            isShrinkResources = true
            if (useEnvironmentSigning || signingFile.exists()) signingConfig = signingConfigs.getByName("release")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}
flutter { source = "../.." }
