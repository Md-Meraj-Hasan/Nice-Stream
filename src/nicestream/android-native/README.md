# NiceStream Android Background Audio & Safe-Area Setup

1. Add `implementation("androidx.media:media:1.7.0")` inside `android/app/build.gradle` dependencies.
2. Copy `NiceStreamPlaybackService.kt`, `NiceStreamAudioPlugin.kt`, and `MainActivity.kt` into `android/app/src/main/java/com/nicestream/audio/`.
3. Add the permissions and `<service android:foregroundServiceType="mediaPlayback">` from `AndroidManifest-snippet.xml` into `android/app/src/main/AndroidManifest.xml`.
4. Note: `MainActivity.kt` applies `WindowInsetsCompat` padding so the UI never overlaps the top status bar or bottom navigation bar, and requests `POST_NOTIFICATIONS` on Android 13+.
