plugins { id("com.android.application") }

// Local clips are only for the isolated player test app.
val prepareSamples = tasks.register<Sync>("prepareSamples") {
    val source = rootProject.layout.projectDirectory.dir("../apple/WWP")
    from(source) { include("scene*.mp4", "scene*.srt") }
    from(source.dir("Assets.xcassets")) {
        include("scene*.imageset/*.jpg", "brand.imageset/brand.png")
        eachFile { path = name }
        includeEmptyDirs = false
    }
    into(layout.buildDirectory.dir("generated/wwpAssets"))
}

val prepareIcon = tasks.register<Sync>("prepareIcon") {
    from(rootProject.file("../apple/WWP/Assets.xcassets/brand.imageset/brand.png"))
    into(layout.buildDirectory.dir("generated/wwpRes/drawable-nodpi"))
}

android {
    sourceSets["main"].res.directories.add("build/generated/wwpRes")
    namespace = "local.wwp.cinema"
    compileSdk { version = release(37) { minorApiLevel = 0 } }
    defaultConfig {
        applicationId = "local.wwp.cinema"
        minSdk = 28
        targetSdk = 37
        versionCode = 100
        versionName = "0.100"
        buildConfigField("boolean", "CATALOG_TEST", "false")
    }
    buildFeatures { buildConfig = true }
    buildTypes {
        create("fixture") {
            initWith(getByName("debug"))
            applicationIdSuffix = ".fixture"
            matchingFallbacks += "debug"
            buildConfigField("boolean", "CATALOG_TEST", "true")
        }
    }
    sourceSets["fixture"].assets.directories.add("build/generated/wwpAssets")
    androidResources { noCompress += "mp4" }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("androidx.annotation:annotation:1.8.0")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.11.1")
}
tasks.named("preBuild") { dependsOn(prepareIcon) }

tasks.matching { it.name == "mergeFixtureAssets" }.configureEach { dependsOn(prepareSamples) }
