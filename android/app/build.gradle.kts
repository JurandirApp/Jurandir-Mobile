import java.util.Properties
import java.util.Base64
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // FlutterFire: exige android/app/google-services.json (flutterfire configure).
    id("com.google.gms.google-services")
}

// Assinatura de release lida de android/key.properties (fora do git — ver .gitignore).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "br.app.jurandir"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (chamar-garçom) exige core library desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // App ID do Google Play. `br.app.jurandir` (conta pessoal antiga) está preso
        // naquela conta; a conta de organização usa este novo App ID. O `namespace`
        // (br.app.jurandir) segue interno — não precisa casar com o applicationId.
        applicationId = "br.app.jurandirgarcomdigital"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        // Play exige targetSdk >= 36 (Android 16) para novos apps/atualizações.
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Assina com o keystore de release se houver key.properties; senão cai no
            // debug (permite `flutter run --release` local sem o keystore).
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
            // R8 ligado (aviso do Play: otimização de código DEX abaixo do limite).
            // Antes ficava desligado porque removia classes do ML Kit/mobile_scanner
            // (câmera quebrava só no release) — as regras de keep estão em
            // proguard-rules.pro. Testar o scanner no release após mexer aqui.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Trava: versão de loja SEM a configuração de produção (dart_defines.prod.json)
// sai apontando pra http://localhost:3000 e com o Google Pay em TESTE — o app
// abre mas não carrega nada. Aconteceu nos .aab 1.0.14 a 1.0.19 (build 46).
// Agora o build de release falha se API_BASE_URL não vier no --dart-define.
// Gerar sempre com: flutter build appbundle --release --dart-define-from-file=dart_defines.prod.json
val dartDefines: List<String> = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.mapNotNull { s: String -> runCatching { String(Base64.getDecoder().decode(s)) }.getOrNull() }
    ?: emptyList()
gradle.taskGraph.whenReady {
    val isRelease = allTasks.any { it.project == project && it.name.contains("Release") }
    val apiUrl = dartDefines.firstOrNull { it.startsWith("API_BASE_URL=") }?.substringAfter("=")
    if (isRelease && (apiUrl == null || apiUrl.contains("localhost"))) {
        throw GradleException(
            "Build de release sem a configuração de produção. Use: " +
                "flutter build appbundle --release --dart-define-from-file=dart_defines.prod.json",
        )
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
    // Exigido pelo flutter_local_notifications (desugaring da lib padrão do Java 8+).
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // 16 KB page size (exigência do Google Play desde nov/2025). O mobile_scanner
    // 5.2.3 trazia bibliotecas nativas de 4 KB — libbarhopper_v3.so (ML Kit barcode)
    // e libimage_processing_util_jni.so (CameraX). Estas versões alinham os .so a
    // 16 KB. Gradle resolve pelo maior, então sobrepõem as versões antigas do plugin.
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    implementation("androidx.camera:camera-core:1.4.1")
    implementation("androidx.camera:camera-camera2:1.4.1")
    implementation("androidx.camera:camera-lifecycle:1.4.1")
    implementation("androidx.camera:camera-view:1.4.1")
}
