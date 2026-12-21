plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "dev.yord.toolkit"
    compileSdk = 36
    defaultConfig {
        applicationId = "dev.yord.toolkit"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    val compose = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(compose)
    androidTestImplementation(compose)
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}

// Vite bundles the same engine modules and specialist editors as the site.
val repository = rootDir.resolve("../..")
val toolkitAssets = layout.buildDirectory.dir("generated/toolkit/assets")
val bundleToolKit by tasks.registering(Exec::class) {
    workingDir(repository)
    inputs.files(fileTree(repository.resolve("src")), fileTree(repository.resolve("public")),
        repository.resolve("tsconfig.app.json"), repository.resolve("package.json"),
        fileTree(rootDir.resolve("runtime")), repository.resolve("scripts/build-android.mjs"),
        repository.resolve("vite.config.ts"), repository.resolve("package-lock.json"))
    outputs.dir(toolkitAssets)
    commandLine("node", "scripts/build-android.mjs")
}
android.sourceSets["main"].assets.srcDir(toolkitAssets)
tasks.named("preBuild") { dependsOn(bundleToolKit) }

val deviceFixtures = layout.buildDirectory.dir("generated/device-fixtures")
val generateDeviceFixtures by tasks.registering(Exec::class) {
    workingDir(repository)
    inputs.files(fileTree(repository.resolve("src/core")), fileTree(repository.resolve("tests/e2e/fixtures")),
        fileTree(rootDir.resolve("checks")))
    outputs.dir(deviceFixtures)
    commandLine("node", "native/android/checks/device-fixtures.mjs")
}
android.sourceSets["androidTest"].assets.srcDir(deviceFixtures)
tasks.matching { it.name == "mergeDebugAndroidTestAssets" }.configureEach { dependsOn(generateDeviceFixtures) }
