# Flutter R8 / ProGuard Rules for Release Builds

# Flutter Engine rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep Flutter Activity and Application
-keep class * extends io.flutter.embedding.android.FlutterActivity
-keep class * extends io.flutter.app.FlutterApplication

# AndroidX and Lifecycle rules
-keep class androidx.lifecycle.** { *; }
-keep class androidx.activity.** { *; }
-keep class androidx.core.view.** { *; }

# Preserve annotations and signatures for reflection / plugins
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod
-keepattributes Exceptions
-keepattributes SourceFile,LineNumberTable

# Prevent obfuscation of native methods
-keepclasseswithmembernames class * {
    native <methods>;
}

# Keep serializable and parcelable classes
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

-keepclassmembers class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator *;
}

# Ignore warnings for third-party libraries if they don't break runtime
-dontwarn io.flutter.**
-dontwarn androidx.**
# OnDeviceErrorClassifier reads the AICore error code by reflection
-keep class com.google.mlkit.genai.common.GenAiException { public int getErrorCode(); }
-dontwarn com.google.mlkit.genai.common.**
# MediaPipe Tasks (HandLandmarker): JNI and protobuf reflection need unrenamed classes in release
-keep class com.google.mediapipe.** { *; }
-dontwarn com.google.mediapipe.**
# Protobuf used by MediaPipe graph/options serialization (reflective field access)
-keep class com.google.protobuf.** { *; }
-dontwarn com.google.protobuf.**
# Optional compile-time-only deps referenced by MediaPipe
# Flogger (MediaPipe logging) finds its caller by class name on the stack; renaming throws 'no caller found on the stack'
-keep class com.google.common.flogger.** { *; }
-dontwarn com.google.common.flogger.**
-dontwarn com.google.auto.value.**
-dontwarn javax.lang.model.**
