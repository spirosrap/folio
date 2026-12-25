import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Release signing comes from the environment, so no key or password is ever in the repository.
val signing = listOf("FOLIO_ANDROID_KEYSTORE", "FOLIO_ANDROID_STORE_PASSWORD", "FOLIO_ANDROID_KEY_ALIAS", "FOLIO_ANDROID_KEY_PASSWORD")
    .associateWith { System.getenv(it) }
val canSign = signing.values.all { !it.isNullOrBlank() }

android {
    namespace = "com.spiros.folio"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.spiros.folio"
        minSdk = 29
        targetSdk = 36
        versionCode = 2
        versionName = "1.1.0"
    }

    signingConfigs {
        if (canSign) {
            create("release") {
                storeFile = file(signing.getValue("FOLIO_ANDROID_KEYSTORE")!!)
                storePassword = signing["FOLIO_ANDROID_STORE_PASSWORD"]
                keyAlias = signing["FOLIO_ANDROID_KEY_ALIAS"]
                keyPassword = signing["FOLIO_ANDROID_KEY_PASSWORD"]
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (canSign) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions { unitTests.isReturnDefaultValues = true }
    lint { abortOnError = true; warningsAsErrors = false }
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

dependencies {
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("androidx.activity:activity-ktx:1.10.1")
    implementation("androidx.fragment:fragment-ktx:1.8.9") // the code scanner brings an old one that breaks activity results
    implementation("androidx.work:work-runtime-ktx:2.12.0")
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
