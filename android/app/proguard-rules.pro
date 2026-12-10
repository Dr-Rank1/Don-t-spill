# Keep Flutter embedding & MainActivity entrypoints cleanly.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.yourname.dontspill.** { *; }

# Keep JNI native callbacks used by C++ / SoLoud audio engine.
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class flutter.soloud.** { *; }

# Preserve reflection-invoked Mobile Ads / UMP bridge classes.
-keep class io.flutter.plugins.googlemobileads.** { *; }
-keep class com.google.android.gms.ads.** { *; }
-keep class com.google.android.ump.** { *; }
# R8 full mode strips unreferenced constructors of RoomDatabase / InputMerger subclasses.
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
}
-keep class * extends androidx.work.InputMerger {
    public <init>();
}
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
# Ignore optional Play Core deferred-components classes not bundled by default.
-dontwarn com.google.android.play.core.**
-dontwarn com.google.errorprone.annotations.**
