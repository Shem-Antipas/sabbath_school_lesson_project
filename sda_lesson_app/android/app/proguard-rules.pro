# Keep manifest-referenced Android components safe from shrinking/obfuscation.
-keep class com.ryanheise.audioservice.AudioService { *; }
-keep class com.ryanheise.audioservice.MediaButtonReceiver { *; }

# Keep local-notification receivers and related classes in release builds.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
