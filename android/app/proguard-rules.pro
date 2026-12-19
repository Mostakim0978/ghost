# BILLMASTER PRO — R8 / ProGuard Keep Rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep SQLite native bindings & Flutter Secure Storage
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-dontwarn javax.annotation.**
-dontwarn org.bouncycastle.**
-dontwarn com.google.android.play.core.**
-dontwarn com.google.errorprone.annotations.**
