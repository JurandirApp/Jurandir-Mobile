# Regras do R8 (release). O R8 ficou desligado até a 1.0.18 porque removia
# classes que o ML Kit / mobile_scanner carregam por reflexão (câmera quebrava
# só no release). Estas regras mantêm o que é carregado por reflexão/JNI e
# deixam o resto ser otimizado (aviso do Play "otimização de código DEX").

# --- Flutter (embedding + plugins registrados por reflexão) ---
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# --- mobile_scanner / ML Kit barcode / CameraX ---
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode_bundled.** { *; }
-keep class com.google.android.libraries.barhopper.** { *; }
-keep class com.google.photos.** { *; }
-keep class androidx.camera.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn androidx.camera.**

# --- flutter_local_notifications (usa Gson + reflexão nos agendamentos) ---
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

# --- Google Pay (plugin pay) ---
-keep class io.flutter.plugins.pay.** { *; }
-keep class com.google.android.gms.wallet.** { *; }
-dontwarn com.google.android.gms.wallet.**

# --- Firebase Messaging (push do chamar-garçom) ---
-keep class io.flutter.plugins.firebase.** { *; }
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# --- WebView (3DS da Tuna, fingerprint) — ponte JS precisa dos nomes ---
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class io.flutter.plugins.webviewflutter.** { *; }

# --- Play Core (deferred components do Flutter; não usamos, só silencia) ---
-dontwarn com.google.android.play.core.**
