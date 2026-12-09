import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeys = Properties().apply {
    val config = rootProject.file("key.properties")
    if (config.isFile) config.inputStream().use { load(it) }
}

fun releaseValue(key: String): String? = releaseKeys.getProperty(key)?.takeIf { it.isNotBlank() }
val releaseStore = releaseValue("storeFile")?.let { rootProject.file(it) }

val verifyLuRelease by tasks.registering {
    group = "verification"
    description = "Requires an explicit HTTPS API and the owner's Android release signing."
    doLast {
        // Flutter forwards --dart-define entries to Gradle as base64 strings.
        val api = providers.gradleProperty("dart-defines").orNull.orEmpty()
            .split(',')
            .mapNotNull { runCatching { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }.getOrNull() }
            .filter { it.startsWith("API_BASE_URL=") }
            .singleOrNull()?.substringAfter('=')?.trim()
        val uri = api?.let { runCatching { URI(it) }.getOrNull() }
        val host = uri?.host?.lowercase()?.removeSuffix(".")?.removePrefix("[")?.removeSuffix("]").orEmpty()
        val local = host == "localhost" || host.endsWith(".localhost") ||
            host.startsWith("127.") || host in setOf("::1", "0.0.0.0", "10.0.2.2")
        if (uri == null || !uri.scheme.equals("https", ignoreCase = true) || host.isEmpty() || local ||
            uri.rawUserInfo != null || uri.rawQuery != null || uri.rawFragment != null ||
            !uri.path.orEmpty().trimEnd('/').endsWith("/api")
        ) {
            throw GradleException("API_BASE_URL inválida ou ausente: informe uma única URL HTTPS aprovada, sem credenciais e terminando em /api.")
        }

        val missing = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
            .any { releaseValue(it) == null }
        if (missing || releaseStore?.isFile != true) {
            throw GradleException("Assinatura release ausente ou incompleta. Configure android/key.properties com a chave autorizada.")
        }
        if (releaseStore?.name.equals("debug.keystore", ignoreCase = true) ||
            releaseValue("keyAlias").equals("androiddebugkey", ignoreCase = true)
        ) {
            throw GradleException("A chave padrão de debug não pode assinar o release do Salão da Lu.")
        }
    }
}

tasks.configureEach {
    if (name in setOf(
            "compileFlutterBuildRelease", "assembleRelease", "bundleRelease", "packageRelease",
            "packageReleaseBundle", "signReleaseBundle", "validateSigningRelease", "installRelease",
        )
    ) dependsOn(verifyLuRelease)
}

android {
    namespace = "com.salaodalu.salao_da_lu_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.salaodalu.salao_da_lu_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeFile = releaseStore
            storePassword = releaseValue("storePassword")
            keyAlias = releaseValue("keyAlias")
            keyPassword = releaseValue("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}
