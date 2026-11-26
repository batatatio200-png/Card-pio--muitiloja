plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.tiobatata.tv"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.tiobatata.tv"
        minSdk = 23
        targetSdk = 35
        versionCode = 2
        versionName = "0.2.0-terminal-resume"
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.tiobatata.tv"
    compileSdk = 35
    buildFeatures { buildConfig = true }
    defaultConfig {
        applicationId = "com.tiobatata.tv"
        minSdk = 23
        targetSdk = 35
        versionCode = 2
        versionName = "0.2.0-terminal-resume"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField("boolean", "TEST_RECOVERY_ENABLED", "false")
        buildConfigField("String", "TEST_RECOVERY_BASE_URL", "\"\"")
    }
    flavorDimensions += "recovery"
    productFlavors {
        create("internalTest") {
            dimension = "recovery"
            applicationIdSuffix = ".recoverytest"
            versionNameSuffix = "-internal-test"
            // Isolated TEST project only. Release build type below overrides both fields to disabled/blank.
            buildConfigField("boolean", "TEST_RECOVERY_ENABLED", "true")
            buildConfigField("String", "TEST_RECOVERY_BASE_URL", "\"https://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/\"")
        }
    }
    buildTypes {
        getByName("release") {
            buildConfigField("boolean", "TEST_RECOVERY_ENABLED", "false")
            buildConfigField("String", "TEST_RECOVERY_BASE_URL", "\"\"")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    testOptions { unitTests.isIncludeAndroidResources = true }
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.10.1")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-livedata-ktx:2.8.7")
    testImplementation("junit:junit:4.13.2")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("org.robolectric:robolectric:4.14.1")
}
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    testOptions { unitTests.isIncludeAndroidResources = true }
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.10.1")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-livedata-ktx:2.8.7")
    testImplementation("junit:junit:4.13.2")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("org.robolectric:robolectric:4.14.1")
}
