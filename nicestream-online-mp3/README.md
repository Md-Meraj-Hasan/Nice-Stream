# NiceStream

An **ad-free, open-source** Flutter online audio player focused on **India and Pakistan** music — independent tracks, archival recordings, ghazals, classical/folk, Sufi, and Creative Commons releases.

- Repository: `https://github.com/Md-Meraj-Hasan/Online-MP3`
- Zero ads, zero trackers, zero hardcoded API keys.
- Clean dark/light theme with RTL-safe metadata rendering for **Hindi, Urdu, Punjabi, and Roman** text.

## Open & Keyless Audio Sources

1. **Audius API (`https://api.audius.co/v1`)** — primary keyless search & trending discovery for independent artists, with dynamic host discovery fallback via `https://api.audius.co`.
   - Stream candidate URL: `/v1/tracks/{id}/stream?app_name=NiceStream`
   - Quality badge: tagged `320k` as the preferred high-bitrate stream candidate (actual delivered bitrate depends on the creator upload and Audius content node).
2. **Internet Archive Audio API (`https://archive.org/advancedsearch.php` + `/metadata/{id}`)** — keyless search for archival/public-domain India & Pakistan recordings, ghazal recitals, Sufi kalam, and classical music.
   - Prefers **FLAC → 320kbps MP3 → VBR/other MP3 → 128kbps MP3** and automatically attaches a fallback stream URL when a secondary format exists.
3. **Jamendo API (optional, non-commercial Creative Commons)** — disabled by default unless you supply your own key at build time:
   ```bash
   flutter run --dart-define=JAMENDO_CLIENT_ID=YOUR_NON_COMMERCIAL_CLIENT_ID
   ```

## Legal & Licensing Disclaimer

- **NiceStream** does **not** scrape Google Search, bypass DRM, or embed copyrighted commercial label streams or private API keys.
- Playback comes strictly from public, keyless, or user-supplied non-commercial Creative Commons APIs. Respect each track's license (shown inside the Now Playing details sheet) when downloading/caching or redistributing recordings.

## Features

- **Unified Multi-Source Search & Discovery** across Audius, Internet Archive, and optional Jamendo with source dropdown (`All Sources`, `Audius`, `Internet Archive`, `Jamendo CC`) and debounced search.
- **Region / Genre / Quality Filters**: `All`, `Ghazal`, `Sufi`, `Indie`, `Archive`, `320k`, `FLAC`, `Coke Studio`, `Hindi`, `Urdu`, `Punjabi`, `Classical`, `Instrumental`.
- **Quality Sorting**: automatically sorts results `FLAC > 320kbps > 128kbps > unknown`.
- **Smooth Streaming Engine**: `just_audio` + `audio_session` + `audio_service` with `ConcatenatingAudioSource` lazy preloading, HTTP Range-friendly headers, automatic fallback to secondary stream URL or next track on failure, and Android lock-screen / notification media controls (Play, Pause, Next, Previous, Seek).
- **Offline Library & Cache (`sqflite`)**: persistent **Favorites**, **Playlists**, **Listening History**, and optional user-cached offline audio files (`Downloads` tab).
- **Responsive UI**: Dark/Light theme toggle, RTL-safe text rendering, docked mini-player with seekbar, and expandable Now Playing queue sheet.

## Project Structure

```text
.
├── .github/workflows/debug-apk.yml
├── android/app/src/main/AndroidManifest.xml
├── analysis_options.yaml
├── pubspec.yaml
├── README.md
├── lib/
│   ├── main.dart
│   ├── models/track.dart
│   ├── providers/nicestream_providers.dart
│   ├── screens/home_screen.dart
│   ├── services/
│   │   ├── archive_service.dart
│   │   ├── audio_player_service.dart
│   │   ├── audius_service.dart
│   │   ├── jamendo_service.dart
│   │   └── library_store.dart
│   └── widgets/mini_player.dart
└── test/track_and_api_test.dart
```

## Quick Start (PowerShell / Windows)

```powershell
# 1. Clone repo
git clone https://github.com/Md-Meraj-Hasan/Online-MP3.git
cd Online-MP3

# 2. (First time only) Generate Android Gradle wrapper files without overwriting lib/ or AndroidManifest.xml
Copy-Item android\app\src\main\AndroidManifest.xml $env:TEMP\NiceStreamManifest.xml -Force
flutter create --platforms=android --org=com.nicestream --project-name=nicestream .
Copy-Item $env:TEMP\NiceStreamManifest.xml android\app\src\main\AndroidManifest.xml -Force

# 3. Fetch packages, analyze, test, and build debug APK
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

## Quick Start (macOS / Linux)

```bash
git clone https://github.com/Md-Meraj-Hasan/Online-MP3.git
cd Online-MP3

# First time only (if android/gradlew is missing)
cp android/app/src/main/AndroidManifest.xml /tmp/NiceStreamManifest.xml
flutter create --platforms=android --org=com.nicestream --project-name=nicestream .
cp /tmp/NiceStreamManifest.xml android/app/src/main/AndroidManifest.xml

flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Output APK path:
```text
build/app/outputs/flutter-apk/app-debug.apk
```

## GitHub Actions Debug APK Pipeline

Every push to `main` runs `.github/workflows/debug-apk.yml`:
1. Installs Java 17 & Flutter stable.
2. Bootstraps Android Gradle scaffolding if absent (preserving `lib/`, `test/`, `pubspec.yaml`, and `AndroidManifest.xml`).
3. Runs `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build apk --debug`.
4. Uploads `NiceStream-debug-apk` (`app-debug.apk`) as a downloadable Actions artifact.

## License

MIT — open source, ad-free, community maintained.
