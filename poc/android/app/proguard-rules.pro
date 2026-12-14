# ML Kit discovers its components through manifest-declared ComponentRegistrars
# and reflection. R8 strips and renames them, after which MlKitContext never
# initialises: InputImage construction throws an NPE deep inside
# mlkit_vision_common, and RemoteModelManager.getInstance() throws while the
# object detection plugin is attaching, which surfaces to Dart as
# MissingPluginException. Both failures look like application bugs and are not.
#
# Minification is currently disabled outright for the PoC (see build.gradle.kts).
# These rules exist so re-enabling it is a one-line change rather than another
# round of on-device archaeology.

-keep class com.google.mlkit.** { *; }
-keep interface com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-dontwarn com.google.mlkit.**

# Component discovery is reflective, so the registrars must survive by name.
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google.firebase.components.** { *; }
-dontwarn com.google.firebase.**

-keepnames class * {
    @com.google.android.gms.common.annotation.KeepName *;
}
-keep @com.google.android.gms.common.annotation.KeepName class * { *; }

# The Flutter plugin wrappers are instantiated by GeneratedPluginRegistrant.
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_face_detection.** { *; }
-keep class com.google_mlkit_object_detection.** { *; }

# google_mlkit_object_detection pulls in linkfirebase whether or not the app
# uses Firebase. Without it on the classpath R8 warns rather than failing.
-dontwarn com.google.mlkit.linkfirebase.**
