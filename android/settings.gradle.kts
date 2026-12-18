pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "sumi-android"
include(":sumi-compose")

// The demo app lives with the other demos.
include(":demo")
project(":demo").projectDir = file("../demo/android")

// SumiApp, the Markdown reader, lives with the other apps.
include(":sumi-app")
project(":sumi-app").projectDir = file("../app/android")
