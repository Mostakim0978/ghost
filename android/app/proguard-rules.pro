# Ghost — R8 / ProGuard Hardening & Obfuscation Rules
# Copyright (c) 2026 Mostakim. All Rights Reserved.

-optimizationpasses 3
-repackageclasses 'g'
-allowaccessmodification

# Strip debug & verbose Android logging calls in release builds
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

# Keep required Flutter embedding & plugin entry points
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
