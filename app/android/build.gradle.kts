plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// The repository root, which holds the Rust workspace.
val repoRoot: File = rootDir.parentFile

// `./gradlew -PsumiProUnlocked=true ...` unlocks SumiApp Pro without Google
// Play, for builds made from source (see the README). Store builds leave it
// off.
val proUnlocked: Boolean = providers.gradleProperty("sumiProUnlocked").map(String::toBoolean).getOrElse(false)

android {
    namespace = "agency.kumi.sumi.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "agency.kumi.sumi.app"
        minSdk = 26
        targetSdk = 35
        // App releases are tagged app-vX.Y.Z, like the macOS app.
        versionCode = 1
        versionName = "0.1.0"
        buildConfigField("boolean", "PRO_UNLOCKED", proUnlocked.toString())
    }

    buildFeatures {
        buildConfig = true
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // Release builds are left unsigned here; a release is signed
            // with the store key outside this repository.
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    implementation(project(":sumi-compose"))

    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    // Google Play Billing, for SumiApp Pro.
    implementation("com.android.billingclient:billing:8.3.0")

    testImplementation(composeBom)
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
    testImplementation("androidx.test.ext:junit:1.2.1")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("androidx.compose.ui:ui-test-junit4")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}

// Unit tests run on the host JVM against the Rust library built for the
// host, as for sumi-compose, and for the same reason each test class gets a
// JVM of its own.
tasks.withType<Test>().configureEach {
    dependsOn(":sumi-compose:cargoBuildHost")
    systemProperty("java.library.path", repoRoot.resolve("target/jni/release").absolutePath)
    forkEvery = 1
    testLogging {
        events("passed", "skipped", "failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}
