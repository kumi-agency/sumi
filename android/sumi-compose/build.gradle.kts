plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    `maven-publish`
}

// The repository root, which holds the Rust workspace.
val repoRoot: File = rootDir.parentFile

android {
    namespace = "agency.kumi.sumi.compose"
    compileSdk = 35

    defaultConfig {
        minSdk = 26
        consumerProguardFiles("consumer-rules.pro")
    }

    // libsumi_ffi.so for each ABI, built by scripts/build-android.sh.
    sourceSets["main"].jniLibs.srcDir(repoRoot.resolve("build/android/jniLibs"))

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }

    lint {
        lintConfig = file("lint.xml")
    }

    publishing {
        singleVariant("release") {
            withSourcesJar()
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    api("androidx.compose.runtime:runtime")
    api("androidx.compose.ui:ui")
    api("androidx.compose.foundation:foundation")
    implementation("net.java.dev.jna:jna:5.14.0@aar")

    testImplementation(composeBom)
    // The plain JNA jar carries the native dispatch library for the host,
    // so unit tests can load the Rust library built for the host.
    testImplementation("net.java.dev.jna:jna:5.14.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
    testImplementation("androidx.test.ext:junit:1.2.1")
    testImplementation("androidx.compose.ui:ui-test-junit4")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}

// Unit tests run on the host JVM against the Rust library built for the host.
val cargoBuildHost by tasks.registering(Exec::class) {
    description = "Builds the sumi-ffi library for the host, for unit tests."
    workingDir = repoRoot
    commandLine("cargo", "build", "--release", "-p", "sumi-ffi")
}

tasks.withType<Test>().configureEach {
    dependsOn(cargoBuildHost)
    testLogging {
        events("passed", "skipped", "failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
    systemProperty("jna.library.path", repoRoot.resolve("target/release").absolutePath)
}

publishing {
    publications {
        register<MavenPublication>("release") {
            groupId = providers.gradleProperty("GROUP").get()
            artifactId = "sumi-compose"
            version = providers.gradleProperty("VERSION_NAME").get()
            afterEvaluate { from(components["release"]) }
            pom {
                name.set("sumi-compose")
                description.set("Native Markdown rendering for Jetpack Compose, with a Rust core.")
                url.set("https://github.com/kumi-agency/sumi")
                licenses {
                    license {
                        name.set("MIT")
                        url.set("https://opensource.org/licenses/MIT")
                    }
                    license {
                        name.set("Apache-2.0")
                        url.set("https://www.apache.org/licenses/LICENSE-2.0")
                    }
                }
                scm {
                    url.set("https://github.com/kumi-agency/sumi")
                }
            }
        }
    }
}
