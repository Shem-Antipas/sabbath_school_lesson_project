# Keep manifest-referenced Android components safe from shrinking/obfuscation.
-keep class com.ryanheise.audioservice.AudioService { *; }
-keep class com.ryanheise.audioservice.MediaButtonReceiver { *; }

