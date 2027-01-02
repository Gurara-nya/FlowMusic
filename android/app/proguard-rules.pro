# FlowMusic Android release keep rules
-keep class com.gurara.flowmusic.** { *; }
-keep class com.ryanheise.audioservice.** { *; }

# Keep AndroidX MediaBrowser / MediaSession compat parcelables and callbacks
-keep class android.support.v4.media.** { *; }
-keep class androidx.media.** { *; }

# Keep Audioplayers & ExoPlayer / Media3 reflection entrypoints
-keep class xyz.luan.audioplayers.** { *; }
-keepclassmembers class androidx.media3.** {
    public <init>(...);
}
-keepclassmembers class com.google.android.exoplayer2.** {
    public <init>(...);
}
-dontwarn com.google.android.exoplayer2.**
-dontwarn androidx.media3.**
